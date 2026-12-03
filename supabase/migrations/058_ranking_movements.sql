-- 058: rank movements since yesterday, server-side stable ordering, live team emblems.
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
    select * from public.quota_counts(p_challenge, null)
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
-- Existing cached rows lack the new previous-week field.
delete from public.ranking_cache;
create or replace function public.ranking_bundle(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare mode text; rows jsonb; active_day boolean; weekly_comparison boolean; today date:=(now() at time zone 'America/Toronto')::date; wk date:=date_trunc('week',p_week::timestamp)::date;
begin
  select c.team_scoring,(c.status='published' and not c.archived and today between c.starts_on and c.ends_on) into mode,active_day from public.challenges c
  where c.id = p_challenge and public.app_active()
    and (c.status <> 'draft' or public.is_admin());
  if not found then return null; end if;
  weekly_comparison:=active_day and wk=date_trunc('week',today::timestamp)::date and today>wk;
  rows := public.cached_ranking_members(p_challenge, wk);
  return (
    with members as (
      select * from jsonb_to_recordset(rows) as m(
        id uuid, team_id uuid, points numeric, weekly_points numeric, previous_points numeric, previous_weekly_points numeric,
        activity_count bigint, weekly_activity_count bigint, quota_count bigint
      )
    ), individuals as (
      select m.id, coalesce(e.display_name,p.display_name) name, m.points, m.weekly_points,m.previous_points,m.previous_weekly_points,
        m.activity_count, m.weekly_activity_count, m.quota_count
      from members m join public.profiles p on p.id = m.id join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id
    ), collective as materialized (
      select a.team_id,sum(a.points) points,coalesce(sum(a.points) filter(where a.activity_date between wk and wk+6),0) weekly_points,
       coalesce(sum(a.points) filter(where a.activity_date<today),0) previous_points,
       coalesce(sum(a.points) filter(where a.activity_date between wk and wk+6 and a.activity_date<today),0) previous_weekly_points
      from public.collective_bonus_awards(p_challenge,null) a group by a.team_id
    ), teams as (
      select t.id, t.name,t.emblem,
        (case when mode = 'average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
        (case when mode = 'average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points,
        (case when mode = 'average' then avg(m.previous_points) else sum(m.previous_points) end)+coalesce(max(b.previous_points),0) previous_points,
        (case when mode = 'average' then avg(m.previous_weekly_points) else sum(m.previous_weekly_points) end)+coalesce(max(b.previous_weekly_points),0) previous_weekly_points,
        sum(m.activity_count)::bigint activity_count,
        sum(m.weekly_activity_count)::bigint weekly_activity_count,
        sum(m.quota_count)::bigint quota_count
      from members m join public.teams t on t.id = m.team_id and t.challenge_id = p_challenge
      left join collective b on b.team_id=t.id
      group by t.id, t.name,t.emblem
    ), all_scores as (
      select 'individual'::text category,i.id,i.name,i.points,i.weekly_points,i.previous_points,i.previous_weekly_points,i.activity_count,i.weekly_activity_count,i.quota_count,null::text emblem from individuals i
      union all select 'team',t.id,t.name,t.points,t.weekly_points,t.previous_points,t.previous_weekly_points,t.activity_count,t.weekly_activity_count,t.quota_count,t.emblem from teams t
    ), positions as (
      select s.*,row_number() over(partition by category order by points desc,name,id) total_rank,
        row_number() over(partition by category order by weekly_points desc,name,id) weekly_rank,
        row_number() over(partition by category order by quota_count desc,points desc,name,id) quota_rank,
        row_number() over(partition by category order by previous_points desc,name,id) old_total_rank,
        row_number() over(partition by category order by previous_weekly_points desc,name,id) old_weekly_rank
      from all_scores s
    ), result as (
      select p.category,p.total_rank,(to_jsonb(p)-'category'-'previous_points'-'previous_weekly_points'-'old_total_rank'-'old_weekly_rank')||
       jsonb_build_object('rank_change',case when active_day then p.old_total_rank-p.total_rank end,
        'weekly_rank_change',case when weekly_comparison then p.old_weekly_rank-p.weekly_rank end) item
      from positions p
    )
    select jsonb_build_object(
      'individual', (select coalesce(jsonb_agg(r.item order by r.total_rank), '[]'::jsonb) from result r where r.category='individual'),
      'teams', (select coalesce(jsonb_agg(r.item order by r.total_rank), '[]'::jsonb) from result r where r.category='team')
    )
  );
end;
$$;
notify pgrst,'reload schema';
commit;
