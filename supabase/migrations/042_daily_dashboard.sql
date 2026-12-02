-- 042: daily ranking comparisons based on declared activity dates (Toronto).
-- Retain the shared ranking cache, compute both totals in one pass; no scheduler.
begin;
create or replace function public.compute_ranking_members(p_challenge uuid, p_week date)
returns jsonb language sql stable security definer set search_path = '' as $$
  with day as (select (now() at time zone 'America/Toronto')::date d),
  quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,
      sum(a.quantity) q, coalesce(sum(a.quantity) filter(where a.activity_date<day.d),0) before_q
    from public.activities a cross join day where a.challenge_id=p_challenge group by 1,2,3
  ), scores as (
    select q.user_id,q.wk,
      public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
      public.compute_rule_points(q.before_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
    from quantities q join public.rules r on r.id=q.rule_id
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.group_bonus_days(p_challenge) b cross join day
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.bonus_claims b cross join day where b.challenge_id=p_challenge
    union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points,case when b.activity_date<day.d then b.points else 0 end from public.automatic_bonus_days(p_challenge) b cross join day
  ), totals as (
    select m.user_id,m.team_id,coalesce(sum(s.pts),0) points,
      coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) weekly_points,
      coalesce(sum(s.before_pts),0) previous_points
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
    select * from public.quota_counts(p_challenge, null)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', s.user_id,
    'team_id', s.team_id,
    'points', s.points,
    'previous_points', s.previous_points,
    'weekly_points', s.weekly_points,
    'activity_count', coalesce(c.n, 0),
    'weekly_activity_count', coalesce(c.wn, 0),
    'quota_count', coalesce(q.n, 0)
  )), '[]'::jsonb)
  from totals s
  left join counts c on c.user_id = s.user_id
  left join quotas q on q.user_id = s.user_id;
$$;
create or replace function public.cached_ranking_members(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare rev bigint; result jsonb; wk date;
begin
  wk := date_trunc('week', p_week::timestamp)::date;
  if wk is null then raise exception 'Semaine manquante'; end if;
  select c.members into result
  from public.ranking_cache c
  left join public.ranking_revisions r on r.challenge_id = c.challenge_id
  where c.challenge_id = p_challenge and c.week_start = wk
    and c.revision = coalesce(r.revision, 0)
    and c.computed_at > clock_timestamp() - interval '30 minutes'
    and (c.computed_at at time zone 'America/Toronto')::date=(now() at time zone 'America/Toronto')::date;
  if found then return result; end if;

  perform pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:' || p_challenge::text, 0));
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
  on conflict (challenge_id) do update set
    week_start = excluded.week_start, revision = excluded.revision,
    computed_at = excluded.computed_at, members = excluded.members
  where public.ranking_cache.revision <= excluded.revision;
  return result;
end;
$$;
create or replace function public.my_dashboard_summary(p_challenge uuid,p_week date)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare c public.challenges%rowtype; own_team uuid; rows jsonb; uid uuid:=auth.uid(); active_day boolean;
begin
 select ch.* into c from public.challenges ch join public.memberships m on m.challenge_id=ch.id
 where ch.id=p_challenge and m.user_id=uid and public.app_active() and (ch.status<>'draft' or public.can_manage_event(ch.id));
 if not found then return null;end if;
 select m.team_id into own_team from public.memberships m where m.challenge_id=p_challenge and m.user_id=uid;
 active_day:=c.status='published' and not c.archived and (now() at time zone 'America/Toronto')::date between c.starts_on and c.ends_on;
 rows:=public.cached_ranking_members(p_challenge,p_week);
 return (
 with members as materialized (
   select m.*,coalesce(e.display_name,p.display_name) name
   from jsonb_to_recordset(rows) as m(id uuid,team_id uuid,points numeric,previous_points numeric,weekly_points numeric,quota_count bigint)
   join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id join public.profiles p on p.id=m.id
 ), individuals as (
   select m.*,row_number() over(order by points desc,name,id) position,
    row_number() over(order by previous_points desc,name,id) previous_position,count(*) over() participant_count from members m
 ), team_scores as (
   select t.id,t.name,case when c.team_scoring='average' then avg(m.points) else sum(m.points) end points,
     case when c.team_scoring='average' then avg(m.previous_points) else sum(m.previous_points) end previous_points,
     case when c.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end weekly_points
   from members m join public.teams t on t.id=m.team_id and t.challenge_id=p_challenge group by t.id,t.name
 ), team_ranks as (
   select t.*,row_number() over(order by points desc,name,id) position,
     row_number() over(order by previous_points desc,name,id) previous_position,count(*) over() team_count from team_scores t
 )
 select jsonb_build_object(
  'quota_count',i.quota_count,'points',i.points,'rank',i.position,'participant_count',i.participant_count,
  'daily_points',case when active_day then i.points-i.previous_points end,
  'rank_change',case when active_day then i.previous_position-i.position end,
  'featured_bonuses',public.featured_bonuses(p_challenge),
  'team',(select jsonb_build_object('team_id',t.id,'mode',c.team_scoring,'points',t.points,'weekly_points',t.weekly_points,'rank',t.position,'team_count',t.team_count,
     'daily_points',case when active_day then t.points-t.previous_points end,'rank_change',case when active_day then t.previous_position-t.position end)
   from team_ranks t where t.id=own_team)
 ) from individuals i where i.id=uid
 );
end$$;
delete from public.ranking_cache;
notify pgrst,'reload schema';
commit;
