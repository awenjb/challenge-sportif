-- 017: cumulative weekly quotas per participant and team.
begin;
-- A quota counts once per sport per Monday-based week, even if both its full-rate
-- threshold and its points cap are reached. No bonus contributes to a sport quota.
create function public.leaderboard_with_quotas(p_challenge uuid,p_week date,p_teams boolean)
returns table(id uuid,name text,points numeric,weekly_points numeric,activity_count bigint,weekly_activity_count bigint,quota_count bigint)
language sql stable security definer set search_path='' as $$
 with allowed as (
 select c.id from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from public.activities a join allowed c on c.id=a.challenge_id
 group by a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date
 ), reached as (
 select q.user_id,count(*) n
 from quantities q join public.rules r on r.id=q.rule_id
 where q.q>0 and (
 (r.full_rate_limit is not null and q.q>=r.full_rate_limit)
 or (r.weekly_points_cap is not null and public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)>=r.weekly_points_cap)
 )
 group by q.user_id
 ), counts as (
 select m.user_id entity_id,coalesce(a.n,0)::bigint n
 from public.memberships m join allowed c on c.id=m.challenge_id left join reached a on a.user_id=m.user_id where not p_teams
 union all
 select m.team_id,coalesce(sum(a.n),0)::bigint
 from public.memberships m join allowed c on c.id=m.challenge_id left join reached a on a.user_id=m.user_id
 where p_teams and m.team_id is not null group by m.team_id
 )
 select l.id,l.name,l.points,l.weekly_points,l.activity_count,l.weekly_activity_count,coalesce(c.n,0)::bigint
 from public.leaderboard_details(p_challenge,p_week,p_teams) l left join counts c on c.entity_id=l.id
 order by l.points desc,l.name,l.id
$$;
revoke execute on function public.leaderboard_with_quotas(uuid,date,boolean) from public,anon,authenticated;
grant execute on function public.leaderboard_with_quotas(uuid,date,boolean) to authenticated;
notify pgrst,'reload schema';
commit;
