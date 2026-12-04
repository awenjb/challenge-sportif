-- 080: richer feed with real weekly marginal points, quota markers and on-demand reactions.
begin;
create or replace function event_private.decorate_feed(p_challenge uuid,p_rows jsonb,p_user uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with entries as materialized (select e.item,e.ordinality from jsonb_array_elements(coalesce(p_rows,'[]'::jsonb)) with ordinality e(item,ordinality)),
 scored as materialized (
 select e.ordinality, case when a.id is not null then jsonb_build_object('points',s.after_pts-s.before_pts,'quota_reached',((r.full_rate_limit is not null and q.total>=r.full_rate_limit) or (r.weekly_points_cap is not null and s.after_pts>=r.weekly_points_cap)) and not ((r.full_rate_limit is not null and q.total-a.quantity>=r.full_rate_limit) or (r.weekly_points_cap is not null and s.before_pts>=r.weekly_points_cap))) else '{}'::jsonb end extra
 from entries e left join public.activities a on a.challenge_id=p_challenge and a.id=case when e.item->>'kind'='activity' and e.item->>'id' ~ '^activity:[0-9a-f-]{36}select r.entry_id,count(*) filter(where r.reaction='flame') flame,count(*) filter(where r.reaction='clap') clap,
 count(*) filter(where r.reaction='strength') strength,max(r.reaction) filter(where r.user_id=p_user) mine
 from public.feed_reactions r join entries e on e.item->>'id'=r.entry_id where r.challenge_id=p_challenge group by r.entry_id)
 select coalesce(jsonb_agg(e.item||s.extra||jsonb_build_object('reactions',jsonb_build_object('flame',coalesce(c.flame,0),'clap',coalesce(c.clap,0),'strength',coalesce(c.strength,0),'mine',c.mine)) order by e.ordinality),'[]'::jsonb)
 from entries e join scored s on s.ordinality=e.ordinality left join counts c on c.entry_id=e.item->>'id'
$$;
revoke all on function event_private.decorate_feed(uuid,jsonb,uuid) from public,anon,authenticated;
 then split_part(e.item->>'id',':',2)::uuid end and event_private.can_view_activity(p_challenge,a.user_id)
 left join public.rules r on r.id=a.rule_id and r.challenge_id=a.challenge_id
 left join lateral (select coalesce(sum(x.quantity),0) total from public.activities x where x.challenge_id=a.challenge_id and x.user_id=a.user_id and x.rule_id=a.rule_id and x.activity_date>=date_trunc('week',a.activity_date::timestamp)::date and (x.activity_date,x.id)<=(a.activity_date,a.id)) q on a.id is not null
 left join lateral (select public.compute_rule_points(q.total,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) after_pts,public.compute_rule_points(q.total-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts) s on a.id is not null
 ),
 counts as (select r.entry_id,count(*) filter(where r.reaction='flame') flame,count(*) filter(where r.reaction='clap') clap,
 count(*) filter(where r.reaction='strength') strength,max(r.reaction) filter(where r.user_id=p_user) mine
 from public.feed_reactions r join entries e on e.item->>'id'=r.entry_id where r.challenge_id=p_challenge group by r.entry_id)
 select coalesce(jsonb_agg(e.item||jsonb_build_object('reactions',jsonb_build_object('flame',coalesce(c.flame,0),'clap',coalesce(c.clap,0),'strength',coalesce(c.strength,0),'mine',c.mine)) order by e.ordinality),'[]'::jsonb)
 from entries e left join counts c on c.entry_id=e.item->>'id'
$$;
revoke all on function event_private.decorate_feed(uuid,jsonb,uuid) from public,anon,authenticated;
create or replace function public.event_feed_page(p_challenge uuid,p_filter text default 'all',p_before timestamptz default null,p_before_id text default null,p_limit integer default 12) returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare own_team uuid; uid uuid:=auth.uid(); n integer:=least(30,greatest(1,coalesce(p_limit,12)));
begin
 if p_filter is null or p_filter not in ('all','team','success','mine') or (p_before is null)<>(p_before_id is null) then raise exception 'Filtre ou curseur invalide';end if;
 select m.team_id into own_team from public.memberships m join public.challenges c on c.id=m.challenge_id where m.challenge_id=p_challenge and m.user_id=uid and c.status<>'draft' and public.app_active();
 if not found then raise exception 'Accès à cet événement refusé' using errcode='42501';end if;
 return (
 with reps as materialized (
  select distinct on (m.team_id,case when m.team_id is null then m.user_id end) m.user_id from public.memberships m
  where m.challenge_id=p_challenge and p_filter<>'mine' and (p_filter<>'team' or m.user_id=uid or (own_team is not null and m.team_id=own_team))
  and (exists(select 1 from public.event_successes s where s.challenge_id=p_challenge and s.enabled)
    or exists(select 1 from public.collective_bonuses b where b.challenge_id=p_challenge and b.enabled and b.visible)
    or exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.enabled and b.criterion='team_points' and (b.show_team_progress or m.team_id=own_team)))
  order by m.team_id,case when m.team_id is null then m.user_id end,m.user_id
 ), activity_rows as materialized (
  select 'activity:'||a.id::text id,coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto') sort_at,
    jsonb_build_object('id','activity:'||a.id::text,'kind','activity','user_id',a.user_id,'team_id',null,'actor',coalesce(m.display_name,p.display_name),
     'label',r.label,'activity_date',a.activity_date,'occurred_at',a.submitted_at,'quantity',a.quantity,'unit',r.unit,'points',null,'icon',null) item
  from public.activities a join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id
   join public.profiles p on p.id=a.user_id join public.rules r on r.id=a.rule_id and r.challenge_id=a.challenge_id
  where a.challenge_id=p_challenge and p_filter<>'success' and (p_filter<>'mine' or a.user_id=uid) and event_private.can_view_activity(p_challenge,a.user_id)
   and (p_filter<>'team' or m.user_id=uid or (own_team is not null and m.team_id=own_team))
   and (p_before is null or (coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto'),'activity:'||a.id::text)<(p_before,p_before_id))
  order by sort_at desc,id desc limit n+1
 ), reward_rows as (
  select e.item->>'id' id,(e.item->>'activity_date')::date::timestamp at time zone 'America/Toronto' sort_at,e.item
  from reps r cross join lateral jsonb_array_elements(event_private.feed_reward_rows(p_challenge,r.user_id)) e(item)
  where e.item->>'kind'<>'team_bonus' or (e.item->>'team_id')::uuid=own_team or exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.id::text=left(split_part(e.item->>'id',':',3),36) and b.show_team_progress)
 ), candidates as (
  select * from activity_rows union all select * from reward_rows r where p_before is null or (r.sort_at,r.id)<(p_before,p_before_id)
 ), page as materialized (select * from candidates order by sort_at desc,id desc limit n+1),
 shown as materialized (select * from page order by sort_at desc,id desc limit n)
 select jsonb_build_object('rows',event_private.decorate_feed(p_challenge,(select coalesce(jsonb_agg(s.item order by s.sort_at desc,s.id desc),'[]'::jsonb) from shown s),uid),
  'next',case when (select count(*) from page)>n then (select jsonb_build_object('at',s.sort_at,'id',s.id) from shown s order by s.sort_at,s.id limit 1) else null end)
 );
end$$;
create or replace function public.feed_reaction_people(p_challenge uuid,p_entry text,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare uid uuid:=auth.uid(); aid uuid; actor_id uuid; rep_id uuid; kind text:=split_part(p_entry,':',1);
begin
 if not public.app_active() or not exists(select 1 from public.memberships m join public.challenges c on c.id=m.challenge_id where m.challenge_id=p_challenge and m.user_id=uid and c.status<>'draft') then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_entry is null or length(p_entry)>200 then raise exception 'Réaction invalide';end if;
 if kind='activity' then
  if p_entry !~ '^activity:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Actualité invalide';end if;
  aid:=split_part(p_entry,':',2)::uuid;
  perform 1 from public.activities a where a.id=aid and a.challenge_id=p_challenge and event_private.can_view_activity(p_challenge,a.user_id);
  if not found then raise exception 'Actualité introuvable';end if;
 elsif kind in ('honor','team-honor','team-bonus','collective-bonus') then
  if split_part(p_entry,':',2) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Actualité invalide';end if;
  actor_id:=split_part(p_entry,':',2)::uuid;
  if kind='team-bonus' and not exists(select 1 from public.memberships m where m.challenge_id=p_challenge and m.user_id=uid and m.team_id=actor_id) and not exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.id::text=left(split_part(p_entry,':',3),36) and b.show_team_progress) then raise exception 'Actualité introuvable';end if;
  select m.user_id into rep_id from public.memberships m where m.challenge_id=p_challenge and ((kind='honor' and m.user_id=actor_id) or (kind<>'honor' and m.team_id=actor_id)) order by m.user_id limit 1;
  if rep_id is null or not exists(select 1 from jsonb_array_elements(event_private.feed_reward_rows(p_challenge,rep_id)) e where e->>'id'=p_entry) then raise exception 'Actualité introuvable';end if;
 else raise exception 'Actualité invalide';end if;

 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.name,x.user_id),'[]'::jsonb) from (
 select r.user_id,coalesce(m.display_name,p.display_name) name,r.reaction
 from public.feed_reactions r join public.memberships m on m.challenge_id=r.challenge_id and m.user_id=r.user_id join public.profiles p on p.id=r.user_id
 where r.challenge_id=p_challenge and r.entry_id=p_entry order by name,r.user_id limit 51 offset greatest(0,coalesce(p_offset,0))
 ) x);
end$$;
revoke all on function public.feed_reaction_people(uuid,text,integer) from public,anon,authenticated;
grant execute on function public.feed_reaction_people(uuid,text,integer) to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 80 $$;
notify pgrst,'reload schema';
commit;
