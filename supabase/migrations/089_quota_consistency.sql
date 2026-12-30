-- 089: consistent earned quotas and success progress.
-- Zero scoring thresholds remain valid settings (e.g. zero points allowed),
-- but they are NOT positive achievements: count only a strictly positive
-- distance/quantity threshold or a strictly positive points cap.
begin;
create or replace function event_private.quota_reached(p_quantity numeric,p_points numeric,p_limit numeric,p_cap numeric)
returns boolean language sql immutable set search_path='' as $$
 select coalesce(p_quantity>0 and ((p_limit>0 and p_quantity>=p_limit)
   or (p_cap>0 and p_points>=p_cap)),false)
$$;
revoke all on function event_private.quota_reached(numeric,numeric,numeric,numeric) from public,anon,authenticated;

create or replace function public.quota_counts(p_challenge uuid,p_user uuid) returns table(user_id uuid,n bigint)
language sql stable security definer set search_path='' set jit=off as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from public.activities a where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user)
 group by a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date
 )
 select q.user_id,count(*) from quantities q join public.rules r on r.id=q.rule_id
 where event_private.quota_reached(
  q.q,
  case when r.weekly_points_cap>0 then public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end,
  r.full_rate_limit,r.weekly_points_cap
 )
 group by q.user_id
$$;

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
    where event_private.quota_reached(s.q,s.pts,s.full_rate_limit,s.weekly_points_cap) group by s.user_id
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

create or replace function public.base_success_awards_from_bonuses(p_challenge uuid,p_user uuid,p_include_peers boolean,p_bonus_rows jsonb)
returns table(id text,activity_date date,label text,description text,scope text,icon text,user_id uuid)
language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and s.criterion<>'success_count' and (s.scope='personal' or o.team_id is not null)
 ), members as materialized (
  select m.user_id from public.memberships m cross join own o
  where m.challenge_id=p_challenge and (m.user_id=o.user_id or (m.team_id=o.team_id and (p_include_peers or exists(select 1 from config where scope='team'))))
 ), acts as materialized (
  select a.id,a.user_id,a.rule_id,a.activity_date,a.quantity,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and exists(select 1 from config)
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('quota_count','sport_points')) group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   case when r.weekly_points_cap>0 or exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end pts,
   case when exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where event_private.quota_reached(s.cumulative_q,s.pts,s.full_rate_limit,s.weekly_points_cap)
  group by s.user_id,s.rule_id,s.wk
 ), bonus_rows as materialized (
  select b.user_id,b.activity_date from jsonb_to_recordset(coalesce(p_bonus_rows,'[]'::jsonb)) b(user_id uuid,activity_date date)
  join members m on m.user_id=b.user_id where exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from public.bonus_claims b join members m on m.user_id=b.user_id where p_bonus_rows is null and b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
 ), signals as (
  select c.id,a.user_id,a.activity_date,a.rule_id,
   case when c.criterion='activity' and c.rule_id is not null then a.quantity else 1::numeric end amount
  from config c join acts a on (c.rule_id is null or c.rule_id=a.rule_id)
  where c.criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak')
  union all select c.id,a.user_id,a.activity_date,a.rule_id,c.threshold from config c join acts a on a.rule_id=c.rule_id and a.quantity>=c.threshold where c.criterion='single_activity'
  union all select c.id,a.user_id,a.activity_date,a.rule_id,1::numeric from config c join acts a on a.rule_id=any(c.required_rule_ids) where c.criterion='specific_sports'
  union all select c.id,s.user_id,s.activity_date,s.rule_id,s.pts-s.before_pts from config c cross join sport s where c.criterion='sport_points'
  union all select c.id,q.user_id,q.activity_date,q.rule_id,1::numeric from config c cross join quota_dates q where c.criterion='quota_count'
  union all select c.id,b.user_id,b.activity_date,null::uuid,1::numeric from config c cross join bonus_rows b where c.criterion='bonus_count'
 ), eligible as (
  select s.*,c.criterion,c.threshold,c.frequency,
   case when c.criterion='weekly_days' or c.frequency='weekly' then date_trunc('week',s.activity_date::timestamp)::date when c.frequency='daily' then s.activity_date else c.starts_on end bucket
  from signals s join config c on c.id=s.id
  where s.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from s.activity_date)::smallint=any(c.weekdays)
    and (c.scope='team' or p_include_peers or s.user_id=p_user)
 ), increments as (
  select id,user_id,bucket,activity_date,sum(amount) amount from eligible where criterion not in ('diversity','specific_sports','weekly_days','streak') group by 1,2,3,4
  union all select id,user_id,bucket,min(activity_date),1::numeric from eligible where criterion in ('diversity','specific_sports') group by id,user_id,bucket,rule_id
  union all select distinct id,user_id,bucket,activity_date,1::numeric from eligible where criterion='weekly_days'
 ), by_day as (
  select id,user_id,bucket,activity_date,sum(amount) amount from increments group by 1,2,3,4
 ), cumulative as (
  select d.*,sum(amount) over(partition by id,user_id,bucket order by activity_date rows unbounded preceding) total from by_day d
 ), streak_days as (
  select d.*,activity_date-(row_number() over(partition by id,user_id,bucket order by activity_date))::int island
  from (select distinct id,user_id,bucket,activity_date from eligible where criterion='streak') d
 ), streak_runs as (
  select d.*,row_number() over(partition by id,user_id,bucket,island order by activity_date) total from streak_days d
 ), crossings as (
  select x.id,x.user_id,x.bucket,min(x.activity_date) activity_date
  from (select id,user_id,bucket,activity_date,total from cumulative union all select id,user_id,bucket,activity_date,total from streak_runs) x
  join config c on c.id=x.id where x.total>=c.threshold group by 1,2,3
 ), achieved as (
  select x.id,x.bucket,x.activity_date,x.user_id from crossings x join config c on c.id=x.id where c.scope='personal' and (p_include_peers or x.user_id=p_user)
  union all
  select x.id,x.bucket,max(x.activity_date),null::uuid from crossings x join config c on c.id=x.id where c.scope='team' group by 1,2
  having count(*)=(select count(*) from members) and count(*)>=2
  union all
  select c.id,c.starts_on,d.activity_date,null::uuid
  from config c cross join own o cross join lateral public.team_size_crossing(p_challenge,o.team_id,c.threshold::int,c.starts_on,c.ends_on,c.weekdays) d
  where c.criterion='team_size' and c.scope='team'
 ), ordered as (
  select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select c.id::text||'-'||a.bucket::text,a.activity_date,c.title,c.description,c.scope,c.icon,a.user_id
 from ordered a join config c on c.id=a.id where c.frequency<>'once' or a.rn=1
 order by a.activity_date desc,c.title,c.id,a.bucket
$$;

create or replace function public.collective_bonus_evaluation(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,user_id uuid,bucket date,progress numeric,reached_on date)
language sql stable security definer set search_path='' set jit=off as $$
 with config as materialized (
  select b.* from public.collective_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), roster as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null
   and (p_team is null or m.team_id=p_team) and exists(select 1 from config)
 ), acts as materialized (
  select a.user_id,m.team_id,a.rule_id,a.activity_date,a.quantity,a.group_member_ids,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join roster m on m.user_id=a.user_id where a.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.team_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('sport_points','quota_count')) group by 1,2,3,4,5
 ), running as (
  select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   case when r.weekly_points_cap>0 or exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end pts,
   case when exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.team_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where event_private.quota_reached(s.cumulative_q,s.pts,s.full_rate_limit,s.weekly_points_cap)
  group by s.user_id,s.team_id,s.rule_id,s.wk
 ), personal_bonuses as materialized (
  select b.user_id,b.activity_date from public.bonus_claims b where b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all select b.user_id,b.activity_date from (select 1 where exists(select 1 from config where criterion='bonus_count')) gate cross join lateral public.scoped_group_bonus_days(p_challenge,null,p_team) b
  union all select b.user_id,b.activity_date from (select 1 where exists(select 1 from config where criterion='bonus_count')) gate cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,p_team) b
 ), representatives as (
  select distinct on (m.team_id) m.team_id,m.user_id from roster m where exists(select 1 from config where criterion='success_count') order by m.team_id,m.user_id
 ), success_rows as materialized (
  select r.team_id,a.* from representatives r cross join lateral public.base_success_awards_from_bonuses(p_challenge,r.user_id,true,null) a
 ), owned_successes as (
  select a.team_id,a.user_id,a.activity_date,left(a.id,36) definition_id from success_rows a where a.scope='personal'
  union all select m.team_id,m.user_id,a.activity_date,left(a.id,36) from success_rows a join roster m on m.team_id=a.team_id where a.scope='team'
 ), signals as (
  select c.id,a.team_id,a.user_id,a.activity_date,a.rule_id::text distinct_key,
   case when c.criterion='activity' and c.rule_id is not null then a.quantity else 1::numeric end amount
  from config c join acts a on (c.rule_id is null or c.rule_id=a.rule_id)
  where c.criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak')
  union all select c.id,a.team_id,a.user_id,a.activity_date,null::text,1::numeric from config c cross join acts a where c.criterion='group_activity' and cardinality(a.group_member_ids)>0
  union all select c.id,s.team_id,s.user_id,s.activity_date,s.rule_id::text,s.pts-s.before_pts from config c cross join sport s where c.criterion='sport_points'
  union all select c.id,q.team_id,q.user_id,q.activity_date,q.rule_id::text,1::numeric from config c cross join quota_dates q where c.criterion='quota_count'
  union all select c.id,m.team_id,b.user_id,b.activity_date,null::text,1::numeric from config c cross join personal_bonuses b join roster m on m.user_id=b.user_id where c.criterion='bonus_count'
  union all select c.id,a.team_id,a.user_id,a.activity_date,a.definition_id,1::numeric from config c cross join owned_successes a where c.criterion='success_count'
 ), eligible as (
  select s.*,c.criterion,c.threshold,
   case when c.criterion='weekly_days' or c.frequency='weekly' then date_trunc('week',s.activity_date::timestamp)::date when c.frequency='daily' then s.activity_date else c.starts_on end bucket
  from signals s join config c on c.id=s.id
  where s.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from s.activity_date)::smallint=any(c.weekdays)
 ), increments as (
  select e.id,e.team_id,e.user_id,e.bucket,e.activity_date,sum(e.amount) amount from eligible e where e.criterion not in ('diversity','success_count','weekly_days','streak') group by 1,2,3,4,5
  union all select e.id,e.team_id,e.user_id,e.bucket,min(e.activity_date),1::numeric from eligible e where e.criterion in ('diversity','success_count') group by e.id,e.team_id,e.user_id,e.bucket,e.distinct_key
  union all select distinct e.id,e.team_id,e.user_id,e.bucket,e.activity_date,1::numeric from eligible e where e.criterion='weekly_days'
 ), by_day as (
  select i.id,i.team_id,i.user_id,i.bucket,i.activity_date,sum(i.amount) amount from increments i group by 1,2,3,4,5
 ), cumulative as (
  select d.id,d.team_id,d.user_id,d.bucket,d.activity_date,sum(d.amount) over(partition by d.id,d.user_id,d.bucket order by d.activity_date rows unbounded preceding) total from by_day d
 ), streak_days as (
  select d.*,d.activity_date-(row_number() over(partition by d.id,d.user_id,d.bucket order by d.activity_date))::int island
  from (select distinct e.id,e.team_id,e.user_id,e.bucket,e.activity_date from eligible e where e.criterion='streak') d
 ), streak_runs as (
  select d.id,d.team_id,d.user_id,d.bucket,d.activity_date,(row_number() over(partition by d.id,d.user_id,d.bucket,d.island order by d.activity_date))::numeric total from streak_days d
 ), combined as (
  select * from cumulative union all select * from streak_runs
 ), common_dates as (
  select distinct c.id,a.team_id,a.user_id,a.activity_date,
  case when c.frequency='weekly' then a.wk when c.frequency='daily' then a.activity_date else c.starts_on end bucket
  from config c cross join acts a where c.criterion='same_day' and a.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
  and extract(isodow from a.activity_date)::smallint=any(c.weekdays)
 ), roster_sizes as (
  select r.team_id,count(*)::int n from roster r group by r.team_id
 ), common_counts as (
  select d.id,d.team_id,d.bucket,d.activity_date,count(*)::int n from common_dates d group by 1,2,3,4
 ), common_best as (
  select distinct on (d.id,d.team_id,d.bucket) d.*
  from common_counts d join config c on c.id=d.id join roster_sizes s on s.team_id=d.team_id
  order by d.id,d.team_id,d.bucket,(d.n>=public.collective_required_members(c.participation_mode,c.minimum_members,s.n)) desc,
  case when d.n>=public.collective_required_members(c.participation_mode,c.minimum_members,s.n) then d.activity_date end,
  d.n desc,d.activity_date
 )
 select x.id,x.team_id,x.user_id,x.bucket,max(x.total),min(x.activity_date) filter(where x.total>=c.threshold)
 from combined x join config c on c.id=x.id group by x.id,x.team_id,x.user_id,x.bucket
 union all
 select d.id,d.team_id,d.user_id,d.bucket,1::numeric,d.activity_date from common_dates d join common_best b on b.id=d.id and b.team_id=d.team_id and b.bucket=d.bucket and b.activity_date=d.activity_date
$$;

create or replace function event_private.success_progress(p_challenge uuid,p_user uuid,p_include_peers boolean default true,p_bonus_rows jsonb default null)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and s.criterion<>'success_count' and (s.scope='personal' or o.team_id is not null)
 ), members as materialized (
  select m.user_id from public.memberships m cross join own o
  where m.challenge_id=p_challenge and (m.user_id=o.user_id or (m.team_id=o.team_id and (p_include_peers or exists(select 1 from config where scope='team'))))
 ), acts as materialized (
  select a.id,a.user_id,a.rule_id,a.activity_date,a.quantity,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and exists(select 1 from config)
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('quota_count','sport_points')) group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   case when r.weekly_points_cap>0 or exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end pts,
   case when exists(select 1 from config where criterion='sport_points') then public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where event_private.quota_reached(s.cumulative_q,s.pts,s.full_rate_limit,s.weekly_points_cap)
  group by s.user_id,s.rule_id,s.wk
 ), bonus_rows as materialized (
  select b.user_id,b.activity_date from jsonb_to_recordset(coalesce(p_bonus_rows,'[]'::jsonb)) b(user_id uuid,activity_date date)
  join members m on m.user_id=b.user_id where exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from public.bonus_claims b join members m on m.user_id=b.user_id where p_bonus_rows is null and b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
 ), signals as (
  select c.id,a.user_id,a.activity_date,a.rule_id,
   case when c.criterion='activity' and c.rule_id is not null then a.quantity else 1::numeric end amount
  from config c join acts a on (c.rule_id is null or c.rule_id=a.rule_id)
  where c.criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak')
  union all select c.id,a.user_id,a.activity_date,a.rule_id,a.quantity
  from config c join acts a on a.rule_id=c.rule_id where c.criterion='single_activity'
  union all select c.id,a.user_id,a.activity_date,a.rule_id,1::numeric
  from config c join acts a on a.rule_id=any(c.required_rule_ids) where c.criterion='specific_sports'
  union all select c.id,s.user_id,s.activity_date,s.rule_id,s.pts-s.before_pts from config c cross join sport s where c.criterion='sport_points'
  union all select c.id,q.user_id,q.activity_date,q.rule_id,1::numeric from config c cross join quota_dates q where c.criterion='quota_count'
  union all select c.id,b.user_id,b.activity_date,null::uuid,1::numeric from config c cross join bonus_rows b where c.criterion='bonus_count'
 ), eligible as (
  select s.*,c.criterion,c.threshold,c.frequency,
   case when c.criterion='weekly_days' or c.frequency='weekly' then date_trunc('week',s.activity_date::timestamp)::date when c.frequency='daily' then s.activity_date else c.starts_on end bucket
  from signals s join config c on c.id=s.id
  where s.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from s.activity_date)::smallint=any(c.weekdays)
    and (c.scope='team' or p_include_peers or s.user_id=p_user)
 ), increments as (
  select id,user_id,bucket,activity_date,sum(amount) amount from eligible where criterion not in ('diversity','specific_sports','single_activity','weekly_days','streak') group by 1,2,3,4
  union all select id,user_id,bucket,min(activity_date),1::numeric from eligible where criterion in ('diversity','specific_sports') group by id,user_id,bucket,rule_id
  union all select distinct id,user_id,bucket,activity_date,1::numeric from eligible where criterion='weekly_days'
 ), by_day as (
  select id,user_id,bucket,activity_date,sum(amount) amount from increments group by 1,2,3,4
 ), cumulative as (
  select d.*,sum(amount) over(partition by id,user_id,bucket order by activity_date rows unbounded preceding) total from by_day d
 ), streak_days as (
  select d.*,activity_date-(row_number() over(partition by id,user_id,bucket order by activity_date))::int island
  from (select distinct id,user_id,bucket,activity_date from eligible where criterion='streak') d
 ), streak_runs as (
  select d.*,row_number() over(partition by id,user_id,bucket,island order by activity_date) total from streak_days d

 ), single_amounts as (
 select id,user_id,bucket,max(amount) amount from eligible where criterion='single_activity' group by 1,2,3
 ), base_amounts as (
 select id,user_id,bucket,max(total)::numeric amount from (
  select id,user_id,bucket,total from cumulative union all select id,user_id,bucket,total from streak_runs
 ) q group by id,user_id,bucket
 ), collector_config as (
 select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and s.criterion='success_count' and (s.scope='personal' or o.team_id is not null)
 ), base_awards as materialized (
 select a.* from (select 1 where exists(select 1 from collector_config)) gate
 cross join lateral public.base_success_awards_from_bonuses(p_challenge,p_user,true,null) a
 ), owned_awards as (
 select a.user_id,left(a.id,36) definition_id,a.activity_date from base_awards a where a.scope='personal'
 union all select m.user_id,left(a.id,36),a.activity_date from base_awards a cross join members m where a.scope='team'
 ), collector_amounts as (
 select c.id,a.user_id,case when c.frequency='weekly' then date_trunc('week',a.activity_date::timestamp)::date when c.frequency='daily' then a.activity_date else c.starts_on end bucket,count(distinct a.definition_id)::numeric amount
 from collector_config c join owned_awards a on a.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
 and extract(isodow from a.activity_date)::smallint=any(c.weekdays)
 group by 1,2,3
 ), amounts as (select * from base_amounts union all select * from single_amounts union all select * from collector_amounts),
 definitions as (select * from config union all select * from collector_config),
 personal as (
 select d.id,coalesce(max(a.amount),0) value,d.threshold target,'criterion'::text kind
 from definitions d left join amounts a on a.id=d.id and a.user_id=p_user
 where d.scope='personal' group by d.id,d.threshold
 ), team_buckets as (
 select a.id,a.bucket,count(*) filter(where a.amount>=d.threshold)::numeric value
 from amounts a join definitions d on d.id=a.id where d.scope='team' group by a.id,a.bucket
 ), team as (
 select d.id,coalesce(max(b.value),0) value,greatest(2,(select count(*) from members))::numeric target,'members'::text kind
 from definitions d left join team_buckets b on b.id=d.id where d.scope='team' and d.criterion<>'team_size' group by d.id
 ), team_size as (
 select d.id,(select count(*)::numeric from public.memberships m where m.challenge_id=p_challenge and m.team_id=o.team_id and m.team_joined_on<=eligible.last_day) value,d.threshold target,'members'::text kind
 from definitions d cross join own o cross join lateral (select max(least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n) last_day from generate_series(0,6) g(n) where least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n>=d.starts_on and extract(isodow from least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n)::smallint=any(d.weekdays)) eligible
 where d.criterion='team_size'
 ), result as (select * from personal union all select * from team union all select * from team_size)
 select coalesce(jsonb_object_agg(id::text,jsonb_build_object('value',least(value,target),'target',target,'kind',kind)),'{}'::jsonb) from result
$$;

create or replace function event_private.decorate_feed(p_challenge uuid,p_rows jsonb,p_user uuid) returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with entries as materialized (select e.item,e.ordinality from jsonb_array_elements(coalesce(p_rows,'[]'::jsonb)) with ordinality e(item,ordinality)),
 scored as materialized (
 select e.ordinality, case when a.id is not null then jsonb_build_object('points',s.after_pts-s.before_pts,'quota_reached',event_private.quota_reached(q.total,s.after_pts,r.full_rate_limit,r.weekly_points_cap) and not event_private.quota_reached(q.total-a.quantity,s.before_pts,r.full_rate_limit,r.weekly_points_cap)) else '{}'::jsonb end extra
 from entries e left join public.activities a on a.challenge_id=p_challenge and a.id=case when e.item->>'kind'='activity' and e.item->>'id' ~ '^activity:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then split_part(e.item->>'id',':',2)::uuid end and event_private.can_view_activity(p_challenge,a.user_id)
 left join public.rules r on r.id=a.rule_id and r.challenge_id=a.challenge_id
 left join lateral (select coalesce(sum(x.quantity),0) total from public.activities x where x.challenge_id=a.challenge_id and x.user_id=a.user_id and x.rule_id=a.rule_id and x.activity_date>=date_trunc('week',a.activity_date::timestamp)::date and (x.activity_date,x.id)<=(a.activity_date,a.id)) q on a.id is not null
 left join lateral (select public.compute_rule_points(q.total,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) after_pts,public.compute_rule_points(q.total-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts) s on a.id is not null
 ),
 counts as (select r.entry_id,count(*) filter(where r.reaction='flame') flame,count(*) filter(where r.reaction='clap') clap,
 count(*) filter(where r.reaction='strength') strength,max(r.reaction) filter(where r.user_id=p_user) mine
 from public.feed_reactions r join entries e on e.item->>'id'=r.entry_id where r.challenge_id=p_challenge group by r.entry_id)
 select coalesce(jsonb_agg(e.item||s.extra||jsonb_build_object('reactions',jsonb_build_object('flame',coalesce(c.flame,0),'clap',coalesce(c.clap,0),'strength',coalesce(c.strength,0),'mine',c.mine)) order by e.ordinality),'[]'::jsonb)
 from entries e join scored s on s.ordinality=e.ordinality left join counts c on c.entry_id=e.item->>'id'
$$;

-- Preserve the account privacy setting when exporting program declarations.
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',6,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended,'activity_visibility',p.activity_visibility),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'submitted_at',a.submitted_at,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'reactions',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',r.challenge_id,'entry_id',r.entry_id,'reaction',r.reaction) order by r.challenge_id,r.entry_id),'[]'::jsonb) from public.feed_reactions r where r.user_id=p.id),
 'program_activities',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',a.challenge_id,'session_id',a.session_id,'session',s.title,'date',s.session_date,'sport',s.sport,'unit',s.unit,'target',s.target,'quantity',a.quantity,'updated_at',a.updated_at) order by s.session_date,s.id),'[]'::jsonb) from public.program_activities a join public.program_sessions s on s.id=a.session_id where a.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;

-- Invalidate cached totals computed under the old zero-quota interpretation.
delete from public.ranking_cache;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 89 $$;
notify pgrst,'reload schema';
commit;
