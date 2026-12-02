-- 039: reduce round trips and eliminate redundant score calculations in administration.
begin;
-- Safe to reapply when RPCs already exist. Resolve optional event display names
-- via JSON until 040 installs its direct column references.
create or replace function public.my_app_context() returns jsonb language sql stable security definer set search_path='' as $$
 with me as (
   select p.id,p.display_name,p.suspended,public.is_admin() as is_admin
   from public.profiles p where p.id=auth.uid()
 ), access as materialized (
   select m.challenge_id from public.event_moderators m join me p on p.id=m.user_id where not p.suspended
 )
 select jsonb_build_object(
   'profile',jsonb_build_object('display_name',p.display_name,'suspended',p.suspended),
   'is_admin',p.is_admin,
   'event_ids',coalesce((select jsonb_agg(a.challenge_id order by a.challenge_id) from access a),'[]'::jsonb),
   'challenges',coalesce((select jsonb_agg(to_jsonb(c) order by c.starts_on desc,c.id)
      from public.challenges c where not p.suspended and (c.status<>'draft' or p.is_admin or exists(select 1 from access a where a.challenge_id=c.id))),'[]'::jsonb))
 from me p
$$;
create or replace function public.my_edition_context(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('member',jsonb_build_object('team_id',m.team_id,'display_name',coalesce(to_jsonb(m)->>'display_name',p.display_name)),
 'team',case when t.id is null then null else jsonb_build_object('id',t.id,'name',t.name,'invite_code',t.invite_code,'members',(select count(*) from public.memberships m2 where m2.team_id=t.id)) end)
 from public.memberships m join public.challenges c on c.id=m.challenge_id join public.profiles p on p.id=m.user_id
 left join public.teams t on t.id=m.team_id and t.challenge_id=m.challenge_id
 where m.challenge_id=p_challenge and m.user_id=auth.uid() and public.app_active() and (c.status<>'draft' or public.can_manage_event(c.id))
$$;
create or replace function public.admin_panel_snapshot(p_challenge uuid,p_week date,p_section text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.challenges%rowtype; result jsonb;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_section is null or p_section not in ('scores','activities','rules') then raise exception 'Section inconnue';end if;
 select * into c from public.challenges where id=p_challenge;
 if not found then raise exception 'Édition introuvable';end if;
 result:=jsonb_build_object('challenge',to_jsonb(c),
 'rules',coalesce((select jsonb_agg(to_jsonb(r) order by r.sort_order,r.label,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb),
 'teams','[]'::jsonb,'members','[]'::jsonb,'activity_count',0,'individual','[]'::jsonb,'team_ranks','[]'::jsonb);
 if p_section='rules' then return result;end if;
 if p_section='activities' then
   return result||jsonb_build_object('members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'team_id',m.team_id,'display_name',coalesce(to_jsonb(m)->>'display_name',p.display_name),'suspended',p.suspended) order by coalesce(to_jsonb(m)->>'display_name',p.display_name),m.user_id) from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=c.id),'[]'::jsonb));
 end if;
 -- The expensive scoring function runs once; all three aggregates use the same rows.
 return result||(
 with members as materialized (
   select s.*,coalesce(to_jsonb(m)->>'display_name',p.display_name) display_name,p.suspended from public.score_members(c.id,p_week) s join public.profiles p on p.id=s.user_id join public.memberships m on m.challenge_id=c.id and m.user_id=s.user_id
 ), team_ranks as (
   select t.name,case when c.team_scoring='average' then avg(m.points) else sum(m.points) end points,
   case when c.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end weekly_points
   from members m join public.teams t on t.id=m.team_id and t.challenge_id=c.id group by t.id,t.name
 )
 select jsonb_build_object(
 'teams',coalesce((select jsonb_agg(to_jsonb(t) order by t.name,t.id) from public.teams t where t.challenge_id=c.id),'[]'::jsonb),
 'members',coalesce((select jsonb_agg(to_jsonb(m) order by m.display_name,m.user_id) from members m),'[]'::jsonb),
 'activity_count',(select count(*) from public.activities a where a.challenge_id=c.id),
 'individual',coalesce((select jsonb_agg(jsonb_build_object('name',m.display_name,'points',m.points,'weekly_points',m.weekly_points) order by m.points desc,m.display_name,m.user_id) from members m),'[]'::jsonb),
 'team_ranks',coalesce((select jsonb_agg(to_jsonb(t) order by t.points desc,t.name) from team_ranks t),'[]'::jsonb))
 );
end$$;
-- Keep the existing RPC contract for older clients.
create or replace function public.admin_snapshot(p_challenge uuid,p_week date) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin return public.admin_panel_snapshot(p_challenge,p_week,'scores');end$$;
revoke execute on function public.my_app_context(),public.my_edition_context(uuid),public.admin_panel_snapshot(uuid,date,text) from public,anon,authenticated;
grant execute on function public.my_app_context(),public.my_edition_context(uuid),public.admin_panel_snapshot(uuid,date,text) to authenticated;
create index if not exists activities_admin_challenge_date on public.activities(challenge_id,activity_date desc,id);
create index if not exists activities_admin_challenge_user_date on public.activities(challenge_id,user_id,activity_date desc,id);
-- Exports use bounded pages of 500, without repeating an exact COUNT on every page.
create or replace function public.admin_activities_export_page(p_challenge uuid,p_offset integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q) order by q.activity_date desc,q.id),'[]'::jsonb))
 from (select a.id,a.user_id,coalesce(to_jsonb(m)->>'display_name',p.display_name) display_name,a.rule_id,r.label,r.unit,a.activity_date,a.quantity
 from public.activities a join public.profiles p on p.id=a.user_id join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id join public.rules r on r.id=a.rule_id
 where a.challenge_id=p_challenge order by a.activity_date desc,a.id limit 500 offset greatest(coalesce(p_offset,0),0)) q);
end$$;
revoke execute on function public.admin_activities_export_page(uuid,integer) from public,anon,authenticated;
grant execute on function public.admin_activities_export_page(uuid,integer) to authenticated;
notify pgrst,'reload schema';
commit;
