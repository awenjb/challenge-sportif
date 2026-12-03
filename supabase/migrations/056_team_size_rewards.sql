-- 056: team-size achievements and collective bonuses, independent of activities.
begin;
alter table public.memberships add column if not exists team_joined_on date;
-- Existing team-entry dates are unknown. Record the first observed roster date,
-- rather than inventing historical award dates.
update public.memberships set team_joined_on=(now() at time zone 'America/Toronto')::date where team_id is not null and team_joined_on is null;
create or replace function public.record_team_joined_on() returns trigger language plpgsql set search_path='' as $$
begin
 if new.team_id is null then new.team_joined_on:=null;
 elsif tg_op='INSERT' then new.team_joined_on:=(now() at time zone 'America/Toronto')::date;
 elsif new.team_id is distinct from old.team_id then new.team_joined_on:=(now() at time zone 'America/Toronto')::date;
 else new.team_joined_on:=old.team_joined_on;
 end if;
 return new;
end$$;
drop trigger if exists record_team_joined_on on public.memberships;
create trigger record_team_joined_on before insert or update on public.memberships for each row execute function public.record_team_joined_on();
revoke execute on function public.record_team_joined_on() from public,anon,authenticated;
alter table public.event_successes drop constraint if exists event_successes_criterion_check;
alter table public.event_successes add constraint event_successes_criterion_check check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count','team_size'));
alter table public.event_successes drop constraint if exists success_team_size_check;
alter table public.event_successes add constraint success_team_size_check check(criterion<>'team_size' or (scope='team' and frequency='once' and threshold>=2 and rule_id is null));
alter table public.collective_bonuses drop constraint if exists collective_bonuses_criterion_check;
alter table public.collective_bonuses add constraint collective_bonuses_criterion_check check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count','team_size'));
alter table public.collective_bonuses drop constraint if exists collective_team_size_check;
alter table public.collective_bonuses add constraint collective_team_size_check check(criterion<>'team_size' or (frequency='once' and threshold>=2 and rule_id is null));
-- For current members, the Nth known join date is the first date the threshold
-- is known to have been met. Respect the configured period and admissible days.
create or replace function public.team_size_crossing(p_challenge uuid,p_team uuid,p_threshold integer,p_start date,p_end date,p_weekdays smallint[])
returns table(activity_date date) language sql stable security definer set search_path='' as $$
 with crossing as (
  select m.team_joined_on d from public.memberships m
  where m.challenge_id=p_challenge and m.team_id=p_team and m.team_joined_on is not null
  order by m.team_joined_on,m.user_id offset greatest(p_threshold-1,0) limit 1
 )
 select greatest(c.d,p_start)+g.n from crossing c cross join generate_series(0,6) g(n)
 where greatest(c.d,p_start)+g.n<=least(p_end,(now() at time zone 'America/Toronto')::date)
   and extract(isodow from greatest(c.d,p_start)+g.n)::smallint=any(p_weekdays)
 order by 1 limit 1
$$;
revoke execute on function public.team_size_crossing(uuid,uuid,integer,date,date,smallint[]) from public,anon,authenticated;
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
create or replace function public.collective_bonus_awards(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,bucket date,activity_date date,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with sizes as (
  select m.team_id,count(*)::int n from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null and (p_team is null or m.team_id=p_team) group by m.team_id
 ), qualified as (
  select e.bonus_id,e.team_id,e.bucket,e.reached_on,
   public.collective_required_members(c.participation_mode,c.minimum_members,s.n) required,
   row_number() over(partition by e.bonus_id,e.team_id,e.bucket order by e.reached_on,e.user_id) rn
  from public.collective_bonus_evaluation(p_challenge,p_team) e join sizes s on s.team_id=e.team_id join public.collective_bonuses c on c.id=e.bonus_id
  where e.reached_on is not null and s.n>=2
 ), achieved as (
  select q.bonus_id,q.team_id,q.bucket,q.reached_on activity_date from qualified q where q.rn=q.required
  union all
  select c.id,s.team_id,c.starts_on,d.activity_date
  from public.collective_bonuses c cross join sizes s cross join lateral public.team_size_crossing(p_challenge,s.team_id,c.threshold::int,c.starts_on,c.ends_on,c.weekdays) d
  where c.challenge_id=p_challenge and c.enabled and c.criterion='team_size' and s.n>=c.threshold
 ), ranked as (
  select a.*,row_number() over(partition by a.bonus_id,a.team_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select a.bonus_id,a.team_id,a.bucket,a.activity_date,c.points from ranked a join public.collective_bonuses c on c.id=a.bonus_id
 where c.frequency<>'once' or a.rn=1
$$;
create or replace function public.collective_bonus_cards(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with wk as (select date_trunc('week',p_week::timestamp)::date d),
 roster as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge and m.team_id=p_team
 ), config as materialized (
  select b.*,r.label sport,r.unit from public.collective_bonuses b left join public.rules r on r.id=b.rule_id where b.challenge_id=p_challenge and b.enabled and b.visible
 ), progress as materialized (
  select * from public.collective_bonus_evaluation(p_challenge,p_team)
 ), awards as materialized (
  select a.* from public.collective_bonus_awards(p_challenge,p_team) a join config c on c.id=a.bonus_id
 ), slots as (
  select c.id,case when c.criterion='weekly_days' then coalesce(a.bucket,w.d) else c.starts_on end bucket
  from config c cross join wk w left join awards a on a.bonus_id=c.id
  where c.frequency='once' and ((c.starts_on<=w.d+6 and c.ends_on>=w.d) or a.bonus_id is not null)
  union all select c.id,w.d from config c cross join wk w where c.frequency='weekly' and c.starts_on<=w.d+6 and c.ends_on>=w.d
  union all select c.id,d.day::date from config c cross join wk w cross join lateral generate_series(greatest(w.d,c.starts_on)::timestamp,least(w.d+6,c.ends_on)::timestamp,interval '1 day') d(day)
   where c.frequency='daily' and extract(isodow from d.day)::smallint=any(c.weekdays)
 )
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',c.id,'bucket',s.bucket,'title',c.title,'description',c.description,'criterion',c.criterion,'threshold',c.threshold,'points',c.points,'frequency',c.frequency,
  'participation_mode',c.participation_mode,'minimum_members',c.minimum_members,
  'required_members',case when c.criterion='team_size' then c.threshold::int else public.collective_required_members(c.participation_mode,c.minimum_members,(select count(*)::int from roster)) end,
  'team_size',(select count(*)::int from roster),
  'starts_on',c.starts_on,'ends_on',c.ends_on,'weekdays',c.weekdays,'sport',c.sport,'unit',c.unit,'earned_on',a.activity_date,
  'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.name,'progress',coalesce(e.progress,0),'complete',e.reached_on is not null) order by m.name,m.user_id),'[]'::jsonb)
   from roster m left join progress e on e.bonus_id=c.id and e.bucket=s.bucket and e.user_id=m.user_id)
 ) order by (a.activity_date is not null),c.title,s.bucket,c.id),'[]'::jsonb)
 from slots s join config c on c.id=s.id left join awards a on a.bonus_id=s.id and a.bucket=s.bucket
$$;
revoke execute on function public.base_success_awards_from_bonuses(uuid,uuid,boolean,jsonb),public.collective_bonus_awards(uuid,uuid),public.collective_bonus_cards(uuid,uuid,date) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
