-- 049: award honorary collector distinctions for distinct ordinary successes.
begin;
alter table public.event_successes drop constraint if exists event_successes_criterion_check;
alter table public.event_successes add constraint event_successes_criterion_check check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count'));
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
   public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
   public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where (s.full_rate_limit is not null and s.cumulative_q>=s.full_rate_limit) or (s.weekly_points_cap is not null and s.pts>=s.weekly_points_cap)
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
  select id,user_id,bucket,activity_date,sum(amount) amount from eligible where criterion not in ('diversity','weekly_days','streak') group by 1,2,3,4
  union all select id,user_id,bucket,min(activity_date),1::numeric from eligible where criterion='diversity' group by id,user_id,bucket,rule_id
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
 ), ordered as (
  select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select c.id::text||'-'||a.bucket::text,a.activity_date,c.title,c.description,c.scope,c.icon,a.user_id
 from ordered a join config c on c.id=a.id where c.frequency<>'once' or a.rn=1
 order by a.activity_date desc,c.title,c.id,a.bucket
$$;
revoke execute on function public.base_success_awards_from_bonuses(uuid,uuid,boolean,jsonb) from public,anon,authenticated;
create or replace function public.success_awards_from_bonuses(p_challenge uuid,p_user uuid,p_include_peers boolean,p_bonus_rows jsonb)
returns table(id text,activity_date date,label text,description text,scope text,icon text,user_id uuid)
language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o
  where s.challenge_id=p_challenge and s.enabled and s.criterion='success_count' and (s.scope='personal' or o.team_id is not null)
 ), members as materialized (
  select m.user_id from public.memberships m cross join own o where m.challenge_id=p_challenge
   and (m.user_id=o.user_id or (m.team_id=o.team_id and (p_include_peers or exists(select 1 from config where scope='team'))))
 ), base_awards as materialized (
  select * from public.base_success_awards_from_bonuses(p_challenge,p_user,p_include_peers or exists(select 1 from config where scope='team'),p_bonus_rows)
 ), owned_awards as (
  -- Each member owns their personal awards and the team's common awards.
  select a.user_id,left(a.id,36) definition_id,a.activity_date from base_awards a where a.scope='personal'
  union all
  select m.user_id,left(a.id,36),a.activity_date from base_awards a cross join members m where a.scope='team'
 ), eligible as (
  select c.id,a.user_id,a.definition_id,a.activity_date,c.threshold,c.frequency,
    case when c.frequency='weekly' then date_trunc('week',a.activity_date::timestamp)::date when c.frequency='daily' then a.activity_date else c.starts_on end bucket
  from config c join owned_awards a on a.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from a.activity_date)::smallint=any(c.weekdays)
    and (c.scope='team' or p_include_peers or a.user_id=p_user)
 ), distinct_awards as (
  select e.id,e.user_id,e.bucket,e.definition_id,min(e.activity_date) activity_date,e.threshold
  from eligible e group by e.id,e.user_id,e.bucket,e.definition_id,e.threshold
 ), ranked as (
  select a.*,row_number() over(partition by a.id,a.user_id,a.bucket order by a.activity_date,a.definition_id) n from distinct_awards a
 ), crossings as (
  select r.id,r.user_id,r.bucket,r.activity_date from ranked r where r.n=r.threshold
 ), achieved as (
  select x.id,x.bucket,x.activity_date,x.user_id from crossings x join config c on c.id=x.id where c.scope='personal'
  union all
  select x.id,x.bucket,max(x.activity_date),null::uuid from crossings x join config c on c.id=x.id where c.scope='team' group by x.id,x.bucket
   having count(*)=(select count(*) from members) and count(*)>=2
 ), all_awards as (
  select a.id,a.activity_date,a.label,a.description,a.scope,a.icon,a.user_id from base_awards a
   where p_include_peers or a.scope='team' or a.user_id=p_user
  union all
  select c.id::text||'-'||a.bucket::text,a.activity_date,c.title,c.description,c.scope,c.icon,a.user_id
  from achieved a join config c on c.id=a.id
 )
 select a.id,a.activity_date,a.label,a.description,a.scope,a.icon,a.user_id from all_awards a
 order by a.activity_date desc,a.label,a.id,a.user_id
$$;
revoke execute on function public.success_awards_from_bonuses(uuid,uuid,boolean,jsonb) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
