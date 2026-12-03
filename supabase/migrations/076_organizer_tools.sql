-- 076: organizer tools and scoped optional moderator permissions.
begin;
alter table public.event_moderators add column if not exists rewards boolean not null default true;
alter table public.event_moderators add column if not exists rules boolean not null default true;
alter table public.event_moderators add column if not exists exports boolean not null default true;
alter table public.event_moderators add column if not exists closure boolean not null default true;
create schema if not exists organizer_private;
revoke all on schema organizer_private from public,anon,authenticated;
create or replace function organizer_private.allowed(c uuid,p text) returns boolean
language sql stable security definer set search_path='' as $$
 select public.app_active() and (public.is_admin() or exists(select 1 from public.event_moderators m where m.challenge_id=c and m.user_id=auth.uid() and
 case p when 'rewards' then m.rewards when 'rules' then m.rules when 'exports' then m.exports when 'closure' then m.closure when 'manage' then true else false end))
$$;
revoke all on function organizer_private.allowed(uuid,text) from public,anon,authenticated;
create or replace function public.my_organizer_permissions(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('manage',organizer_private.allowed(p_challenge,'manage'),'rewards',organizer_private.allowed(p_challenge,'rewards'),'rules',organizer_private.allowed(p_challenge,'rules'),'exports',organizer_private.allowed(p_challenge,'exports'),'closure',organizer_private.allowed(p_challenge,'closure'))
$$;
-- Wrap all delegated write paths and the legacy export endpoint, including overloads.
do $$
declare f record; call_args text; condition text; body text; volatility text;
begin
 for f in select p.oid,p.proname,p.proargtypes,p.pronargs,p.prorettype,p.proretset,p.provolatile,
 pg_get_function_arguments(p.oid) args,pg_get_function_identity_arguments(p.oid) identity_args,pg_get_function_result(p.oid) result_type
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind='f' and p.proname in (
 'admin_action','admin_set_status','admin_set_group_bonus','admin_configure_group_bonus','admin_set_bonus_featured','admin_create_bonus','admin_bonus_list','admin_create_automatic_bonus','admin_create_extended_bonus','admin_create_progress_bonus','admin_set_team_bonus_progress','admin_set_profile_bonus_progress','admin_set_bonus_enabled','admin_set_automatic_bonus_enabled','admin_collective_bonuses','admin_save_collective_bonus','admin_set_collective_bonus_enabled','admin_successes','admin_save_success','admin_save_success_v2','admin_move_success','admin_set_success_enabled','admin_delete_success','admin_activities_export_page')
 and has_function_privilege('authenticated',p.oid,'execute')
 loop
  if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='organizer_private' and p.proname=f.proname and p.proargtypes=f.proargtypes) then continue;end if;
  select string_agg('$'||i,',' order by i) into call_args from generate_series(1,f.pronargs)i;
  condition:=case f.proname
   when 'admin_action' then 'case when $1 in (''save_rule'',''delete_rule'') then organizer_private.allowed(($2->>''challenge_id'')::uuid,''rules'') when $1 in (''archive'',''unarchive'') then organizer_private.allowed(($2->>''challenge_id'')::uuid,''closure'') else public.app_active() end'
   when 'admin_set_status' then 'organizer_private.allowed($1,''closure'')'
   when 'admin_activities_export_page' then 'organizer_private.allowed($1,''exports'')'
   when 'admin_set_bonus_enabled' then 'organizer_private.allowed((select challenge_id from public.bonus_events where id=$1),''rewards'')'
   when 'admin_set_automatic_bonus_enabled' then 'organizer_private.allowed((select challenge_id from public.automatic_bonuses where id=$1),''rewards'')'
   else 'organizer_private.allowed($1,''rewards'')' end;
  body:='begin if not coalesce(('||condition||'),false) then raise exception ''Permission insuffisante'' using errcode=''42501''; end if; ';
  body:=body||case when f.proretset then 'return query select * from organizer_private.'||quote_ident(f.proname)||'('||call_args||');' when f.prorettype='void'::regtype then 'perform organizer_private.'||quote_ident(f.proname)||'('||call_args||'); return;' else 'return organizer_private.'||quote_ident(f.proname)||'('||call_args||');' end||' end';
  volatility:=case f.provolatile when 's' then 'stable' when 'i' then 'immutable' else 'volatile' end;
  execute format('alter function public.%I(%s) set schema organizer_private',f.proname,f.identity_args);
  execute format('revoke all on function organizer_private.%I(%s) from public,anon,authenticated',f.proname,f.identity_args);
  execute format('create function public.%I(%s) returns %s language plpgsql %s security definer set search_path='''' as %L',f.proname,f.args,f.result_type,volatility,body);
  execute format('revoke all on function public.%I(%s) from public,anon,authenticated',f.proname,f.identity_args);
  execute format('grant execute on function public.%I(%s) to authenticated',f.proname,f.identity_args);
 end loop;
end$$;
create or replace function public.admin_event_moderators(p_challenge uuid,p_search text default '') returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 return jsonb_build_object('assigned',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'suspended',p.suspended,'rewards',m.rewards,'rules',m.rules,'exports',m.exports,'closure',m.closure) order by p.display_name,p.id)
 from public.event_moderators m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge),'[]'::jsonb),
 'candidates',coalesce((select jsonb_agg(to_jsonb(q)) from (select p.id,p.display_name name from public.profiles p where length(btrim(coalesce(p_search,'')))>=2 and not p.suspended and not exists(select 1 from public.admins a where a.user_id=p.id) and not exists(select 1 from public.event_moderators m where m.challenge_id=p_challenge and m.user_id=p.id) and strpos(lower(p.display_name),lower(btrim(p_search)))>0 order by p.display_name,p.id limit 30) q),'[]'::jsonb));
end$$;
create or replace function public.admin_set_event_moderator(p_challenge uuid,p_user uuid,p_enabled boolean,p_rewards boolean default true,p_rules boolean default true,p_exports boolean default true,p_closure boolean default true) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 lock table public.admins in share row exclusive mode;
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 perform 1 from public.challenges where id=p_challenge for update;
 if not found then raise exception 'Événement introuvable';end if;
 perform 1 from public.profiles where id=p_user for update;
 if not found or p_enabled is null then raise exception 'Compte ou paramètres invalides';end if;
 if p_enabled then
  if exists(select 1 from public.admins where user_id=p_user) or exists(select 1 from public.profiles where id=p_user and suspended) then raise exception 'Compte non admissible';end if;
  insert into public.event_moderators(challenge_id,user_id,rewards,rules,exports,closure) values(p_challenge,p_user,p_rewards,p_rules,p_exports,p_closure)
  on conflict(challenge_id,user_id) do update set rewards=excluded.rewards,rules=excluded.rules,exports=excluded.exports,closure=excluded.closure;
 else delete from public.event_moderators where challenge_id=p_challenge and user_id=p_user;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_event_moderator',p_user::text,jsonb_build_object('challenge_id',p_challenge,'enabled',p_enabled,'rewards',p_rewards,'rules',p_rules,'exports',p_exports,'closure',p_closure));
end$$;
create or replace function public.admin_manage_participant(p_challenge uuid,p_user uuid,p_action text,p_name text) returns void
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; old_name text;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge for update;
 if not found or c.archived or c.status='closed' then raise exception 'Édition en lecture seule';end if;
 select coalesce(m.display_name,p.display_name) into old_name from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge and m.user_id=p_user for update of m;
 if not found then raise exception 'Participant introuvable';end if;
 if p_action='rename' then
  if p_name is null or length(btrim(p_name)) not between 1 and 60 then raise exception 'Nom invalide';end if;
  update public.memberships set display_name=btrim(p_name) where challenge_id=p_challenge and user_id=p_user;
 elsif p_action='remove' then
  if p_name is distinct from old_name then raise exception 'Nom de confirmation incorrect';end if;
  -- Preserve other members' declarations but remove the withdrawn participant from them.
  update public.activities set group_member_ids=array_remove(group_member_ids,p_user) where challenge_id=p_challenge and p_user=any(group_member_ids);
  delete from public.feed_reactions where challenge_id=p_challenge and user_id=p_user;
  delete from public.memberships where challenge_id=p_challenge and user_id=p_user;
 else raise exception 'Action inconnue';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'participant_'||p_action,p_user::text,jsonb_build_object('challenge_id',p_challenge,'before_name',old_name,'name',case when p_action='rename' then btrim(p_name) end));
end$$;
create or replace function organizer_private.rewards(p_challenge uuid) returns table(id text,user_id uuid,team_id uuid,activity_date date,label text,kind text,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 select b.id::text,b.user_id,null::uuid,b.activity_date,e.title,'QR',b.points from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.challenge_id=p_challenge
 union all select 'group-'||b.activity_date,b.user_id,null::uuid,b.activity_date,'Bonus de groupe','Groupe',b.points from public.group_bonus_days(p_challenge)b
 union all select b.bonus_id::text||'-'||b.activity_date,b.user_id,null::uuid,b.activity_date,b.title,'Automatique',b.points from public.automatic_bonus_days(p_challenge)b
 union all select a.bonus_id::text||'-'||a.bucket::text,null::uuid,a.team_id,a.activity_date,c.title,'Collectif',a.points from public.collective_bonus_awards(p_challenge,null)a join public.collective_bonuses c on c.id=a.bonus_id and c.challenge_id=p_challenge
$$;
create or replace function organizer_private.honors(p_challenge uuid) returns table(id text,user_id uuid,team_id uuid,activity_date date,label text,kind text,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with representatives as (
 select distinct on (coalesce(m.team_id,m.user_id)) m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge order by coalesce(m.team_id,m.user_id),m.user_id
 )
 select a.id,a.user_id,case when a.scope='team' then r.team_id end,a.activity_date,a.label,a.scope,null::numeric
 from representatives r cross join lateral public.success_awards_for_view(p_challenge,r.user_id,true)a
$$;
revoke all on function organizer_private.rewards(uuid),organizer_private.honors(uuid) from public,anon,authenticated;
create or replace function public.admin_organizer_overview(p_challenge uuid,p_week date default null,p_section text default 'dashboard') returns jsonb
language plpgsql volatile security definer set search_path='' set jit=off as $$
declare c public.challenges%rowtype; wk date; result jsonb; bundle jsonb;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge;
 if not found then return null;end if;
 wk:=date_trunc('week',coalesce(p_week,(now() at time zone 'America/Toronto')::date)::timestamp)::date;
 if p_section is null or p_section not in ('dashboard','participants','exports') then raise exception 'Section inconnue';end if;
 if p_section='exports' then
  if not organizer_private.allowed(p_challenge,'exports') then raise exception 'Accès refusé' using errcode='42501';end if;
  bundle:=public.ranking_bundle(p_challenge,wk);
 end if;
 -- Draft rankings are available to the existing admin snapshot; use score_members directly here.
 with roster as materialized (
 select m.user_id,m.team_id,coalesce(m.display_name,p.display_name) name,p.suspended,s.points,s.weekly_points,t.name team
 from public.memberships m join public.profiles p on p.id=m.user_id left join public.teams t on t.id=m.team_id left join (select x.id user_id,x.points,x.weekly_points from jsonb_to_recordset(coalesce(bundle->'individual','[]'::jsonb)) x(id uuid,points numeric,weekly_points numeric) union all select s.user_id,s.points,s.weekly_points from public.score_members(p_challenge,wk)s where bundle is null) s on s.user_id=m.user_id where m.challenge_id=p_challenge
 ), acts as materialized (
 select a.*,date_trunc('week',a.activity_date::timestamp)::date monday from public.activities a where a.challenge_id=p_challenge
 ), weekly_sport as (
 select a.rule_id,a.user_id,a.monday,sum(a.quantity) quantity,count(*) activities,public.compute_rule_points(sum(a.quantity),r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
 from acts a join public.rules r on r.id=a.rule_id where p_section<>'participants' group by a.rule_id,a.user_id,a.monday,r.id
 ), selected as materialized (select * from acts where p_week is null or monday=wk),
 per_member as (select user_id,count(*) activities,count(distinct activity_date) active_days,max(activity_date) last_activity from selected group by user_id),
 bonus as materialized (select * from organizer_private.rewards(p_challenge) where p_section<>'participants' and (p_week is null or activity_date between wk and wk+6)),
 honors as materialized (select * from organizer_private.honors(p_challenge) where p_section<>'participants' and (p_week is null or activity_date between wk and wk+6)),
 sports as (select r.label,r.unit,sum(s.quantity) quantity,sum(s.activities) activities,sum(s.points) points from weekly_sport s join public.rules r on r.id=s.rule_id where p_week is null or s.monday=wk group by r.id,r.label,r.unit),
 weeks as (select a.monday,count(distinct a.user_id) active,count(*) activities from acts a group by a.monday),
 week_points as (select monday,sum(points) points from weekly_sport group by monday)
 select jsonb_build_object('name',c.name,'participants',(select count(*) from roster),'teams',(select count(*) from public.teams where challenge_id=p_challenge),
 'active',(select count(*) from per_member),'without_team',(select count(*) from roster where team_id is null),'team_options',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name,id),'[]'::jsonb) from public.teams where challenge_id=p_challenge),'activities',(select count(*) from selected),
 'points',(select coalesce(sum(case when p_week is null then points else weekly_points end),0) from roster),
 'bonus_points',(select coalesce(sum(points) filter(where user_id is not null),0) from bonus),'collective_points',(select coalesce(sum(points) filter(where team_id is not null),0) from bonus),
 'bonus_count',(select count(*) from bonus),'success_count',(select count(*) from honors),
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',r.user_id,'name',r.name,'team_id',r.team_id,'team',r.team,'suspended',r.suspended,'points',coalesce(case when p_week is null then r.points else r.weekly_points end,0),'activities',coalesce(m.activities,0),'active_days',coalesce(m.active_days,0),'last_activity',m.last_activity) order by r.name,r.user_id),'[]'::jsonb) from roster r left join per_member m on m.user_id=r.user_id),
 'sports',(select coalesce(jsonb_agg(to_jsonb(s) order by s.points desc,s.label),'[]'::jsonb) from sports s),
 'weeks',(select coalesce(jsonb_agg(jsonb_build_object('week',g.monday,'active',coalesce(w.active,0),'activities',coalesce(w.activities,0),'points',coalesce(p.points,0)) order by g.monday),'[]'::jsonb) from (select d::date monday from generate_series(date_trunc('week',c.starts_on::timestamp),date_trunc('week',least(c.ends_on,(now() at time zone 'America/Toronto')::date)::timestamp),interval '7 days') d where p_section='dashboard' and c.starts_on<=(now() at time zone 'America/Toronto')::date) g left join weeks w using(monday) left join week_points p using(monday)),
 'successes',(select coalesce(jsonb_agg(to_jsonb(z) order by z.count desc,z.label),'[]'::jsonb) from (select label,kind,count(*) from honors group by label,kind)z),
 'rankings',bundle) into result;
 return result;
end$$;
create or replace function public.admin_organizer_export(p_challenge uuid,p_kind text,p_week date default null,p_team uuid default null,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare wk date:=date_trunc('week',coalesce(p_week,(now() at time zone 'America/Toronto')::date)::timestamp)::date; result jsonb;
begin
 if not organizer_private.allowed(p_challenge,'exports') then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_kind not in ('activities','bonuses','successes') or p_kind is null or p_offset is null or p_offset<0 then raise exception 'Export invalide';end if;
 if p_kind='activities' then
  with base as (
   select a.*,date_trunc('week',a.activity_date::timestamp)::date monday,
   sum(a.quantity) over(partition by a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) cumulative
   from public.activities a where a.challenge_id=p_challenge and (p_week is null or a.activity_date between wk and wk+6)
  )
  select coalesce(jsonb_agg(to_jsonb(q) order by q.activity_date,q.id),'[]'::jsonb) into result from (
   select a.id,a.activity_date,coalesce(m.display_name,p.display_name) participant,t.name team,r.label,a.quantity,r.unit,
   public.compute_rule_points(a.cumulative,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)-public.compute_rule_points(a.cumulative-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
   from base a join public.memberships m on m.challenge_id=p_challenge and m.user_id=a.user_id join public.profiles p on p.id=a.user_id join public.rules r on r.id=a.rule_id left join public.teams t on t.id=m.team_id where p_team is null or m.team_id=p_team order by a.activity_date,a.id limit 500 offset p_offset
  ) q;
 else
  with awards as (
   select * from organizer_private.rewards(p_challenge) where p_kind='bonuses'
   union all select * from organizer_private.honors(p_challenge) where p_kind='successes'
  )
  select coalesce(jsonb_agg(to_jsonb(q) order by q.activity_date,q.id,q.participant,q.team,q.owner_id),'[]'::jsonb) into result from (
   select a.id,a.activity_date,coalesce(m.display_name,p.display_name) participant,t.name team,a.label,a.kind,a.points,coalesce(a.user_id,a.team_id) owner_id
   from awards a left join public.memberships m on m.challenge_id=p_challenge and m.user_id=a.user_id left join public.profiles p on p.id=a.user_id left join public.teams t on t.id=coalesce(a.team_id,m.team_id)
   where (p_week is null or a.activity_date between wk and wk+6) and (p_team is null or coalesce(a.team_id,m.team_id)=p_team)
   order by a.activity_date,a.id,coalesce(m.display_name,p.display_name),t.name,coalesce(a.user_id,a.team_id) limit 500 offset p_offset
  )q;
 end if;
 return jsonb_build_object('rows',result);
end$$;
create or replace function public.admin_organizer_audit(p_challenge uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) from (
 select a.id,a.at,a.action,a.target,coalesce(p.display_name,'Compte supprimé') actor
 from public.admin_audit a left join public.profiles p on p.id=a.actor
 where a.detail->>'challenge_id'=p_challenge::text or a.target=p_challenge::text order by a.id desc limit 100
 )q);
end$$;
revoke all on function public.my_organizer_permissions(uuid),public.admin_event_moderators(uuid,text),public.admin_set_event_moderator(uuid,uuid,boolean,boolean,boolean,boolean,boolean),public.admin_manage_participant(uuid,uuid,text,text),public.admin_organizer_overview(uuid,date,text),public.admin_organizer_export(uuid,text,date,uuid,integer),public.admin_organizer_audit(uuid) from public,anon,authenticated;
grant execute on function public.my_organizer_permissions(uuid),public.admin_event_moderators(uuid,text),public.admin_set_event_moderator(uuid,uuid,boolean,boolean,boolean,boolean,boolean),public.admin_manage_participant(uuid,uuid,text,text),public.admin_organizer_overview(uuid,date,text),public.admin_organizer_export(uuid,text,date,uuid,integer),public.admin_organizer_audit(uuid) to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 76 $$;
notify pgrst,'reload schema';
commit;
