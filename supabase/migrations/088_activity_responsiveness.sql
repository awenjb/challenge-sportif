-- 088: make scoring reads cheaper and isolate the first daily write from ranking reads.
-- No change to rates, rounding, quotas or activity policies.
begin;

create or replace function public.compute_ranking_members(p_challenge uuid, p_week date)
returns jsonb language sql stable security definer set search_path = '' set jit=off as $$
  with day as (select (now() at time zone 'America/Toronto')::date d),
  quantities as materialized (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,
      sum(a.quantity) q, coalesce(sum(a.quantity) filter(where a.activity_date<day.d),0) before_q
    from public.activities a cross join day where a.challenge_id=p_challenge group by 1,2,3
  ), sport_scores as materialized (
    select q.user_id,q.wk,q.q,r.full_rate_limit,r.weekly_points_cap,
      public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
      public.compute_rule_points(q.before_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
    from quantities q join public.rules r on r.id=q.rule_id
  ), scores as (
    select user_id,wk,pts,before_pts from sport_scores
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.group_bonus_days(p_challenge) b cross join day
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.bonus_claims b cross join day where b.challenge_id=p_challenge
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.automatic_bonus_days(p_challenge) b cross join day
  ), totals as (
    select m.user_id,m.team_id,coalesce(sum(s.pts),0) points,
      coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) weekly_points,
      coalesce(sum(s.before_pts),0) previous_points,
      coalesce(sum(s.before_pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) previous_weekly_points
    from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
  ), counts as (
    select a.user_id, count(*) n,
      count(*) filter (where a.activity_date >= p_week
        and a.activity_date < p_week + 7) wn
    from (
      select user_id, activity_date from public.activities where challenge_id = p_challenge
      union all
      select user_id, activity_date from public.bonus_claims where challenge_id = p_challenge
    ) a
    group by a.user_id
  ), quotas as (
    select s.user_id,count(*) n from sport_scores s
    where s.q>0 and (
      (s.full_rate_limit is not null and s.q>=s.full_rate_limit)
      or (s.weekly_points_cap is not null and s.pts>=s.weekly_points_cap)
    ) group by s.user_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', s.user_id,
    'team_id', s.team_id,
    'points', s.points,
    'previous_points', s.previous_points,
    'previous_weekly_points', s.previous_weekly_points,
    'weekly_points', s.weekly_points,
    'activity_count', coalesce(c.n, 0),
    'weekly_activity_count', coalesce(c.wn, 0),
    'quota_count', coalesce(q.n, 0)
  )), '[]'::jsonb)
  from totals s
  left join counts c on c.user_id = s.user_id
  left join quotas q on q.user_id = s.user_id;
$$;

-- Cache each requested week independently. Only weeks in the event (or the
-- current week) are persisted, so arbitrary date requests cannot grow the cache.
alter table public.ranking_cache drop constraint ranking_cache_pkey;
alter table public.ranking_cache add primary key(challenge_id,week_start);

create or replace function public.cached_ranking_members(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' set jit=off as $$
declare rev bigint; result jsonb; wk date;
begin
  wk := date_trunc('week', p_week::timestamp)::date;
  if wk is null then raise exception 'Semaine manquante'; end if;
  if wk <> date_trunc('week',(now() at time zone 'America/Toronto'))::date
    and not exists(select 1 from public.challenges c where c.id=p_challenge
      and wk between date_trunc('week',c.starts_on::timestamp)::date
                 and date_trunc('week',c.ends_on::timestamp)::date) then
    return public.compute_ranking_members(p_challenge,wk);
  end if;
  select c.members into result
  from public.ranking_cache c
  left join public.ranking_revisions r on r.challenge_id = c.challenge_id
  where c.challenge_id = p_challenge and c.week_start = wk
    and c.revision = coalesce(r.revision, 0)
    and c.computed_at > clock_timestamp() - interval '30 minutes'
    and (c.computed_at at time zone 'America/Toronto')::date=(now() at time zone 'America/Toronto')::date;
  if found then return result; end if;

  perform pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:' || p_challenge::text || ':' || wk::text, 0));
  select c.members into result
  from public.ranking_cache c
  left join public.ranking_revisions r on r.challenge_id = c.challenge_id
  where c.challenge_id = p_challenge and c.week_start = wk
    and c.revision = coalesce(r.revision, 0)
    and c.computed_at > clock_timestamp() - interval '30 minutes'
    and (c.computed_at at time zone 'America/Toronto')::date=(now() at time zone 'America/Toronto')::date;
  if found then return result; end if;

  select coalesce((select revision from public.ranking_revisions where challenge_id = p_challenge), 0) into rev;
  result := public.compute_ranking_members(p_challenge, wk);
  insert into public.ranking_cache(challenge_id, week_start, revision, computed_at, members)
  values (p_challenge, wk, rev, clock_timestamp(), result)
  on conflict (challenge_id,week_start) do update set
    revision = excluded.revision,
    computed_at = excluded.computed_at, members = excluded.members
  where public.ranking_cache.revision <= excluded.revision;
  return result;
end;
$$;

create or replace function event_private.ensure_daily_rank_reference(p_challenge uuid)
returns jsonb language plpgsql volatile security definer set search_path='' set jit=off as $$
declare d date:=(now() at time zone 'America/Toronto')::date; wk date:=date_trunc('week',d::timestamp)::date; mode text; result jsonb; members_json jsonb;
begin
 select c.team_scoring into mode from public.challenges c where c.id=p_challenge and c.event_type='challenge' and c.status='published' and not c.archived and d between c.starts_on and c.ends_on;
 if not found then return null;end if;
 select jsonb_build_object('individual',r.individual,'teams',r.teams) into result from event_private.daily_rank_reference r where r.challenge_id=p_challenge and r.reference_date=d;
 if found then return result;end if;
 -- Only scoring writes establish the reference; they never wait for the public ranking cache.
 -- Concurrent first writes serialize on a separate lock so the pre-write ranking is frozen once.
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-daily-reference:'||p_challenge::text,0));
 select jsonb_build_object('individual',r.individual,'teams',r.teams) into result from event_private.daily_rank_reference r where r.challenge_id=p_challenge and r.reference_date=d;
 if found then return result;end if;
 -- Reuse a still-valid cache row if available, without taking its lock or writing to it.
 select c.members into members_json from public.ranking_cache c
 left join public.ranking_revisions r on r.challenge_id=c.challenge_id
 where c.challenge_id=p_challenge and c.week_start=wk and c.revision=coalesce(r.revision,0)
 and c.computed_at>clock_timestamp()-interval '30 minutes'
 and (c.computed_at at time zone 'America/Toronto')::date=d;
 if not found then members_json:=public.compute_ranking_members(p_challenge,wk);end if;
 with members as (
  select * from jsonb_to_recordset(members_json) m(id uuid,team_id uuid,points numeric,weekly_points numeric)
 ), individuals as (
  select m.id,coalesce(e.display_name,p.display_name) name,m.points,m.weekly_points from members m join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id join public.profiles p on p.id=m.id
 ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,wk,null)), teams as (
  select t.id,t.name,(case when mode='average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
   (case when mode='average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points
  from members m join public.teams t on t.id=m.team_id and t.challenge_id=p_challenge left join collective b on b.team_id=t.id group by t.id,t.name
 ), all_rows as (
  select 'individual' category,* from individuals union all select 'teams',* from teams
 ), positions as (
  select category,id,row_number() over(partition by category order by points desc,name,id) total_rank,row_number() over(partition by category order by weekly_points desc,name,id) weekly_rank from all_rows
 )
 select jsonb_build_object('individual',coalesce(jsonb_object_agg(id::text,jsonb_build_object('total',total_rank,'week',weekly_rank)) filter(where category='individual'),'{}'::jsonb),
 'teams',coalesce(jsonb_object_agg(id::text,jsonb_build_object('total',total_rank,'week',weekly_rank)) filter(where category='teams'),'{}'::jsonb)) into result from positions;
 insert into event_private.daily_rank_reference(challenge_id,reference_date,individual,teams) values(p_challenge,d,result->'individual',result->'teams')
 on conflict(challenge_id) do update set reference_date=excluded.reference_date,individual=excluded.individual,teams=excluded.teams;
 return result;
end$$;


-- In the absence of a scoring write, there is no position change today.
-- Read after computing the live ranking, never create a baseline on a read.
create or replace function event_private.read_daily_rank_reference(p_challenge uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('individual',r.individual,'teams',r.teams)
 from event_private.daily_rank_reference r where r.challenge_id=p_challenge and r.reference_date=p_day
$$;
revoke all on function event_private.read_daily_rank_reference(uuid,date) from public,anon,authenticated;

create or replace function public.ranking_bundle(p_challenge uuid,p_week date) returns jsonb
language plpgsql volatile security definer set search_path='' set jit=off as $$
declare baseline jsonb; j jsonb; category text; d date:=(now() at time zone 'America/Toronto')::date; wk date:=date_trunc('week',p_week::timestamp)::date; weekly boolean; active_day boolean;
begin
 if exists(select 1 from public.challenges c where c.id=p_challenge and (c.access_mode='private' or not c.listed or not c.outsider_preview)) and not public.event_can_read(p_challenge) then raise exception 'Accès à cet événement refusé' using errcode='42501';end if;
 if not public.app_active() then return null;end if;
 j:=event_private.ranking_bundle(p_challenge,p_week);
 if j is null then return null;end if;
 select exists(select 1 from public.challenges c where c.id=p_challenge and c.event_type='challenge' and c.status='published' and not c.archived and d between c.starts_on and c.ends_on) into active_day;
 if active_day then baseline:=event_private.read_daily_rank_reference(p_challenge,d);end if;
 weekly:=active_day and wk=date_trunc('week',d::timestamp)::date and d>wk;
 foreach category in array array['individual','teams'] loop
  j:=jsonb_set(j,array[category],(select coalesce(jsonb_agg(x.item||jsonb_build_object(
   'rank_change',case when active_day then case when baseline is null then 0 else (baseline->category->(x.item->>'id')->>'total')::int-(x.item->>'total_rank')::int end end,
   'weekly_rank_change',case when weekly then case when baseline is null then 0 else (baseline->category->(x.item->>'id')->>'week')::int-(x.item->>'weekly_rank')::int end end
  ) order by x.ord),'[]'::jsonb) from jsonb_array_elements(j->category) with ordinality x(item,ord)));
 end loop;
 return j;
end$$;
create or replace function public.my_dashboard_summary(p_challenge uuid,p_week date) returns jsonb
language plpgsql volatile security definer set search_path='' set jit=off as $$
declare j jsonb; baseline jsonb; d date:=(now() at time zone 'America/Toronto')::date; active_day boolean;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 if not exists(select 1 from public.memberships m where m.challenge_id=p_challenge and m.user_id=auth.uid()) then return null;end if;
 j:=event_private.my_dashboard_summary(p_challenge,p_week);
 if j is null then return null;end if;
 select exists(select 1 from public.challenges c where c.id=p_challenge and c.event_type='challenge' and c.status='published' and not c.archived and d between c.starts_on and c.ends_on) into active_day;
 if active_day then baseline:=event_private.read_daily_rank_reference(p_challenge,d);end if;
 j:=j||jsonb_build_object('rank_change',case when active_day then case when baseline is null then 0 else (baseline->'individual'->(auth.uid()::text)->>'total')::int-(j->>'rank')::int end end);
 if jsonb_typeof(j->'team')='object' then
  j:=jsonb_set(j,'{team}',(j->'team')||jsonb_build_object('rank_change',case when active_day then case when baseline is null then 0 else (baseline->'teams'->(j->'team'->>'team_id')->>'total')::int-(j->'team'->>'rank')::int end end));
 end if;
 return jsonb_set(j,'{activity_feed}',event_private.decorate_feed(p_challenge,j->'activity_feed',auth.uid()));
end$$;

-- Keep all existing RPC privileges; these replacements do not grant any additional access.
-- Expire old payloads so the first read exercises the new computation.
delete from public.ranking_cache;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 88 $$;
notify pgrst,'reload schema';
commit;
