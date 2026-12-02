-- 034: bound repeated work in edition-wide automatic bonus scoring.
begin;
create or replace function public.scoped_automatic_bonus_days(p_challenge uuid,p_user uuid,p_team uuid)
returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with config as materialized (
 select * from public.automatic_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), targets as materialized (
 select m.user_id,m.team_id from public.memberships m
 where m.challenge_id=p_challenge and (p_user is null or m.user_id=p_user) and (p_team is null or m.team_id=p_team)
 ), relevant_teams as materialized (
 select distinct t.team_id from targets t where t.team_id is not null
 ), team_members as materialized (
 select m.team_id,m.user_id,count(*) over(partition by m.team_id) team_size
 from public.memberships m join relevant_teams t on t.team_id=m.team_id
 where m.challenge_id=p_challenge and exists(select 1 from config where criterion='team_points')
 ), target_activities as materialized (
 select a.user_id,a.rule_id,a.activity_date,a.quantity
 from targets t join public.activities a on a.challenge_id=p_challenge and a.user_id=t.user_id
 where exists(select 1 from config where criterion<>'team_points')
 ), ordinary as (
 select b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency
 from config b join target_activities a on (b.rule_id is null or a.rule_id=b.rule_id)
 where b.criterion='activity' and a.activity_date between b.starts_on and b.ends_on and extract(isodow from a.activity_date)::smallint=any(b.weekdays)
 group by b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.min_quantity having sum(a.quantity)>=b.min_quantity
 ), active_dates as materialized (
 select distinct b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.criterion,b.threshold
 from config b join target_activities a on a.activity_date between b.starts_on and b.ends_on
 where b.criterion in ('weekly_days','streak')
 ), active_numbered as (
 select d.*,row_number() over(partition by d.id,d.user_id,date_trunc('week',d.activity_date::timestamp) order by d.activity_date) week_n,
 d.activity_date-(row_number() over(partition by d.id,d.user_id order by d.activity_date))::int as island
 from active_dates d
 ), streak_numbered as (
 select d.*,row_number() over(partition by d.id,d.user_id,d.island order by d.activity_date) streak_n from active_numbered d
 ), personal_progress as (
 select d.id,d.user_id,d.activity_date,d.title,d.points,d.frequency from streak_numbered d
 where (d.criterion='weekly_days' and d.week_n=d.threshold) or (d.criterion='streak' and mod(d.streak_n::numeric,d.threshold)=0)
 ), sport_daily as materialized (
 select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from team_members m join public.activities a on a.challenge_id=p_challenge and a.user_id=m.user_id where m.team_size>=2
 group by 1,2,3,4
 ), running as (
 select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from sport_daily d
 ), sport_delta as materialized (
 select d.user_id,d.activity_date,d.wk,sum(
 public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 ) points from running d join public.rules r on r.id=d.rule_id group by 1,2,3
 ), team_progress as (
 select b.id,m.team_id,m.team_size,m.user_id,d.wk,d.activity_date,b.threshold,
 sum(d.points) over(partition by b.id,m.user_id,d.wk order by d.activity_date rows unbounded preceding) running_points
 from config b join sport_delta d on d.activity_date between b.starts_on and b.ends_on
 join team_members m on m.user_id=d.user_id where b.criterion='team_points' and m.team_size>=2
 ), member_crossings as materialized (
 select d.id,d.team_id,d.team_size,d.user_id,d.wk,min(d.activity_date) activity_date
 from team_progress d where d.running_points>=d.threshold group by 1,2,3,4,5
 ), team_crossings as materialized (
 select d.id,d.team_id,d.wk,max(d.activity_date) activity_date
 from member_crossings d group by d.id,d.team_id,d.wk,d.team_size having count(*)=d.team_size
 ), team_awards as (
 select b.id,m.user_id,d.activity_date,b.title,b.points,b.frequency
 from team_crossings d join config b on b.id=d.id join targets m on m.team_id=d.team_id
 ), all_awards as (
 select * from ordinary union all select * from personal_progress union all select * from team_awards
 ), numbered as (
 select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date) rn from all_awards a
 )
 select a.id,a.user_id,a.activity_date,a.title,a.points from numbered a where a.frequency='daily' or a.rn=1
$$;
notify pgrst,'reload schema';
commit;
