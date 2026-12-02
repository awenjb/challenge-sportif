-- 033: scoped scoring reads, no persisted score duplication.
begin;
create index if not exists memberships_challenge_team_user on public.memberships(challenge_id,team_id,user_id) where team_id is not null;
create or replace function public.scoped_automatic_bonus_days(p_challenge uuid,p_user uuid,p_team uuid)
returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric)
language sql stable security definer set search_path='' as $$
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
 ), ordinary as (
 select b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency
 from config b join public.activities a on a.challenge_id=p_challenge and (b.rule_id is null or a.rule_id=b.rule_id) join targets t on t.user_id=a.user_id
 where b.criterion='activity' and a.activity_date between b.starts_on and b.ends_on and extract(isodow from a.activity_date)::smallint=any(b.weekdays)
 group by b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.min_quantity having sum(a.quantity)>=b.min_quantity
 ), active_dates as (
 select distinct b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.criterion,b.threshold
 from config b join public.activities a on a.challenge_id=p_challenge and a.activity_date between b.starts_on and b.ends_on join targets t on t.user_id=a.user_id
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
 ), sport_daily as (
 select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from team_members m join public.activities a on a.challenge_id=p_challenge and a.user_id=m.user_id where m.team_size>=2
 group by 1,2,3,4
 ), running as (
 select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from sport_daily d
 ), sport_delta as (
 select d.user_id,d.activity_date,d.wk,sum(
 public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 ) points from running d join public.rules r on r.id=d.rule_id group by 1,2,3
 ), team_progress as (
 select b.id,m.team_id,m.team_size,m.user_id,d.wk,d.activity_date,b.threshold,
 sum(d.points) over(partition by b.id,m.user_id,d.wk order by d.activity_date rows unbounded preceding) running_points
 from config b join sport_delta d on d.activity_date between b.starts_on and b.ends_on
 join team_members m on m.user_id=d.user_id where b.criterion='team_points' and m.team_size>=2
 ), member_crossings as (
 select d.id,d.team_id,d.team_size,d.user_id,d.wk,min(d.activity_date) activity_date
 from team_progress d where d.running_points>=d.threshold group by 1,2,3,4,5
 ), team_crossings as (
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
revoke execute on function public.scoped_automatic_bonus_days(uuid,uuid,uuid) from public,anon,authenticated;
create or replace function public.automatic_bonus_days(p_challenge uuid) returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric) language sql stable security definer set search_path='' as $$ select * from public.scoped_automatic_bonus_days(p_challenge,null,null) $$;
create or replace function public.scoped_group_bonus_days(p_challenge uuid,p_user uuid,p_team uuid)
returns table(user_id uuid,activity_date date,points numeric)
language sql stable security definer set search_path = '' as $$
  with eligible_days as (
    select distinct a.user_id, a.activity_date,
      c.group_bonus_points, c.group_bonus_weekly_limit
    from public.activities a
    join public.challenges c on c.id = a.challenge_id
    join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id
    where a.challenge_id = p_challenge and c.group_bonus_points > 0
      and (p_user is null or a.user_id=p_user) and (p_team is null or m.team_id=p_team)
      and cardinality(a.group_member_ids) >= c.group_bonus_min_members
  ), numbered as (
    select d.*, row_number() over (
      partition by d.user_id, date_trunc('week', d.activity_date::timestamp)
      order by d.activity_date
    ) as award_number
    from eligible_days d
  )
  select n.user_id, n.activity_date, n.group_bonus_points
  from numbered n
  where n.award_number <= n.group_bonus_weekly_limit;
$$;
revoke execute on function public.scoped_group_bonus_days(uuid,uuid,uuid) from public,anon,authenticated;
create or replace function public.group_bonus_days(p_challenge uuid) returns table(user_id uuid,activity_date date,points numeric) language sql stable security definer set search_path='' as $$ select * from public.scoped_group_bonus_days(p_challenge,null,null) $$;
create or replace function public.automatic_bonus_rules(p_challenge uuid,p_include_earned boolean) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (select c.id from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())),
 team_rows as materialized (select a.* from allowed x cross join lateral public.scoped_automatic_bonus_days(x.id,auth.uid(),null) a join public.automatic_bonuses b on b.id=a.bonus_id and b.criterion='team_points' where p_include_earned and a.user_id=auth.uid() and exists(select 1 from public.automatic_bonuses t where t.challenge_id=x.id and t.enabled and t.criterion='team_points'))
 select coalesce(jsonb_agg(to_jsonb(b)||jsonb_build_object('sport',r.label,'unit',r.unit,'earned_team_rows',case when b.criterion='team_points' then (select coalesce(jsonb_agg(jsonb_build_object('id',t.bonus_id::text||'-'||t.activity_date::text,'activity_date',t.activity_date,'title',t.title,'points',t.points) order by t.activity_date),'[]'::jsonb) from team_rows t where t.bonus_id=b.id) else '[]'::jsonb end) order by b.starts_on,b.title,b.id),'[]'::jsonb)
 from public.automatic_bonuses b join public.challenges c on c.id=b.challenge_id left join public.rules r on r.id=b.rule_id
 where b.challenge_id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin()) and (b.enabled or public.is_admin())
$$;
revoke execute on function public.automatic_bonus_rules(uuid,boolean) from public,anon,authenticated;
grant execute on function public.automatic_bonus_rules(uuid,boolean) to authenticated;
create or replace function public.automatic_bonus_rules(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$ select public.automatic_bonus_rules(p_challenge,true) $$;
create or replace function public.activity_bonus_awards(p_challenge uuid,p_user uuid) returns table(activity_id uuid,bonus_key text,title text,points numeric) language sql stable security definer set search_path='' as $$
 with group_awards as (
 select a.id,'group-'||b.activity_date::text as bonus_key,'Bonus de groupe'::text as title,b.points
 from public.scoped_group_bonus_days(p_challenge,p_user,null) b join public.challenges c on c.id=p_challenge
 cross join lateral (
 select x.id from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and cardinality(x.group_member_ids)>=c.group_bonus_min_members order by x.id limit 1
 ) a where b.user_id=p_user
 ), auto_awards as (
 select a.id,b.bonus_id::text||'-'||b.activity_date::text,b.title,b.points
 from public.scoped_automatic_bonus_days(p_challenge,p_user,null) b join public.automatic_bonuses r on r.id=b.bonus_id
 cross join lateral (
 select q.id from (
 select x.id,sum(x.quantity) over(order by x.id rows unbounded preceding) as cumulative_q
 from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and (r.rule_id is null or x.rule_id=r.rule_id)
 ) q where q.cumulative_q>=r.min_quantity order by q.id limit 1
 ) a where b.user_id=p_user and r.criterion<>'team_points'
 )
 select * from group_awards union all select * from auto_awards
$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name,c.starts_on,c.ends_on as planned_end,c.group_bonus_points,c.group_bonus_weekly_limit,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as elapsed_end
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), group_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_group_bonus_days(p_challenge,x.user_id,null) a
 ), auto_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_automatic_bonus_days(p_challenge,x.user_id,null) a
 ), group_awards as (
 select a.id,'group-'||b.activity_date::text as bonus_key,'Bonus de groupe'::text as title,b.points
 from group_days b join public.challenges c on c.id=p_challenge
 cross join lateral (
 select x.id from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and cardinality(x.group_member_ids)>=c.group_bonus_min_members order by x.id limit 1
 ) a where b.user_id=p_user
 ), auto_awards as (
 select a.id,b.bonus_id::text||'-'||b.activity_date::text,b.title,b.points
 from auto_days b join public.automatic_bonuses r on r.id=b.bonus_id
 cross join lateral (
 select q.id from (
 select x.id,sum(x.quantity) over(order by x.id rows unbounded preceding) as cumulative_q
 from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and (r.rule_id is null or x.rule_id=r.rule_id)
 ) q where q.cumulative_q>=r.min_quantity order by q.id limit 1
 ) a where b.user_id=p_user and r.criterion<>'team_points'
 ), awards(activity_id,bonus_key,title,points) as materialized (
 select * from group_awards union all select * from auto_awards
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,a.group_member_ids,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), award_tags as (
 select a.activity_id,jsonb_agg(jsonb_build_object('title',a.title,'points',a.points) order by a.title,a.bonus_key) tags from awards a group by a.activity_id
 ), sport_rows as (
 select a.id,a.rule_id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 ,coalesce(t.tags,'[]'::jsonb) as earned_bonuses
 from running a join public.rules r on r.id=a.rule_id left join award_tags t on t.activity_id=a.id
 ), best_friend as (
 select p.id,p.display_name,count(distinct a.id) as activities
 from running a cross join lateral unnest(a.group_member_ids) as peer(user_id)
 join public.profiles p on p.id=peer.user_id
 where peer.user_id<>p_user
 group by p.id,p.display_name
 order by count(distinct a.id) desc,p.display_name,p.id limit 1
 ), favorite as (
 select a.rule_id,a.label,sum(a.points) points from sport_rows a group by a.rule_id,a.label
 having sum(a.points)>0 order by sum(a.points) desc,a.label,a.rule_id limit 1
 ), bonus_rows as (
 select b.id::text as id,b.activity_date,e.title as label,b.points,'qr'::text as kind
 from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join allowed x on x.user_id=b.user_id where b.challenge_id=p_challenge
 union all
 select 'group-'||b.activity_date::text,b.activity_date,'Bonus de groupe',b.points,'group'
 from group_days b
 union all select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic' from auto_days b
 ), sport_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from sport_rows
 ), bonus_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from bonus_rows
 ), stats_days as (
 select activity_date,sum(sport_points) sport_points,sum(bonus_points) bonus_points,sum(activities) activities
 from (
   select activity_date,points sport_points,0::numeric bonus_points,1::integer activities from sport_rows
   union all select activity_date,0::numeric,points,0 from bonus_rows
 ) d where coalesce(p_offset,0)<=0 group by activity_date
 ), stats_sports as (
 select rule_id,label,unit,sum(quantity) quantity,sum(points) points,count(*) activities
 from sport_rows where coalesce(p_offset,0)<=0 group by rule_id,label,unit
 ), rows as (
 select * from sport_rows order by activity_date desc,id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'team',x.team_name,'points',st.total+bt.total,'weekly_points',st.weekly+bt.weekly,
 'total',(select count(*) from sport_rows),
 -- Fingerprint the complete scored history, not just the current page.
 'history_version',(select md5(coalesce(string_agg(md5(to_jsonb(a)::text),'' order by a.activity_date desc,a.id),'')) from sport_rows a),
 'statistics',case when coalesce(p_offset,0)<=0 then jsonb_build_object(
   'starts_on',x.starts_on,'ends_on',x.elapsed_end,
   'streak_bonuses',(select coalesce(jsonb_agg(jsonb_build_object(
     'id',b.id,'title',b.title,'threshold',b.threshold,'points',b.points,'frequency',b.frequency,
     'starts_on',b.starts_on,'ends_on',b.ends_on,
     'earned_count',(select count(*) from bonus_rows a where a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text)
   ) order by b.starts_on,b.title,b.id),'[]'::jsonb) from public.automatic_bonuses b
   where b.challenge_id=p_challenge and b.criterion='streak' and b.enabled and b.show_profile_progress),
   'bonus_max',greatest(bt.total,
     -- At most the configured number of distinct eligible days per Monday-based week.
     coalesce((select sum(least(x.group_bonus_weekly_limit,
       least(x.planned_end,w.monday+6)-greatest(x.starts_on,w.monday)+1)*x.group_bonus_points)
       from (select date_trunc('week',x.starts_on::timestamp)::date+7*n as monday
         from generate_series(0,(date_trunc('week',x.planned_end::timestamp)::date-date_trunc('week',x.starts_on::timestamp)::date)/7) n) w),0)
     -- One QR claim per event; keep points already earned even if the event is disabled.
     +coalesce((select sum(coalesce(b.points,e.points)) from public.bonus_events e
       left join public.bonus_claims b on b.event_id=e.id and b.user_id=x.user_id
       where e.challenge_id=p_challenge and (b.id is not null or (e.enabled and e.starts_on<=x.planned_end and e.ends_on>=x.starts_on))),0)
     -- Upper bound for each recurrence, limited to the scheduled edition.
     +coalesce((select sum(a.points*case when a.frequency='once' then least(d.n,1) else d.n end)
       from public.automatic_bonuses a cross join lateral (
         select case
           when a.criterion='weekly_days' then (select count(*) from (select date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp) wk from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g group by 1 having count(*)>=a.threshold) w)
           when a.criterion='team_points' then (select count(distinct date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp)) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g)
           when a.criterion='streak' then floor(greatest(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)+1)/a.threshold)
           else (select count(*) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g where extract(isodow from greatest(a.starts_on,x.starts_on)+g)::smallint=any(a.weekdays))
         end n
       ) d where a.challenge_id=p_challenge and a.enabled),0)),
   'days',(select coalesce(jsonb_agg(to_jsonb(d) order by d.activity_date),'[]'::jsonb) from stats_days d),
   'sports',(select coalesce(jsonb_agg(to_jsonb(a) order by a.points desc,a.label,a.rule_id),'[]'::jsonb) from stats_sports a)
 ) else null end,
 'quota_count',coalesce((select q.n from public.quota_counts(p_challenge,x.user_id) q where q.user_id=x.user_id),0),
 'sport_total',st.total,
 'favorite_activity',(select jsonb_build_object('label',f.label,'points',f.points) from favorite f),
 'best_friend',(select jsonb_build_object('name',f.display_name,'activities',f.activities) from best_friend f),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',(select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b),
 'bonus_total',bt.total)
 from allowed x cross join sport_totals st cross join bonus_totals bt
$$;
create or replace function public.my_team_details(
  p_challenge uuid,
  p_week date
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  -- Resolve the authenticated member's team and its scoring mode.
  with own as (
    select m.team_id, c.team_scoring, c.max_team_size
    from public.memberships m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = auth.uid()
      and m.challenge_id = p_challenge
      and m.team_id is not null
      and public.app_active()
      and (c.status <> 'draft' or public.is_admin())
  ), roster as materialized (
    select m.user_id,p.display_name from own o join public.memberships m on m.team_id=o.team_id and m.challenge_id=p_challenge
    join public.profiles p on p.id=m.user_id
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
    group by 1,2,3
  ), all_breakdown as materialized (
    select q.user_id, q.rule_id, q.wk, r.label, r.unit, q.quantity,
      public.compute_rule_points(
        q.quantity, r.units_per_point, r.full_rate_limit, r.excess_rate,
        r.second_rate_limit, r.final_rate, r.weekly_points_cap, r.rounding
      ) points
    from quantities q
    join public.rules r on r.id = q.rule_id
  ), breakdown as (
    select * from all_breakdown where wk=date_trunc('week',p_week::timestamp)::date
  -- Keep only genuinely earned bonuses, with the same sources as scoring.
  ), bonus_rows as (
    select b.user_id, b.id::text id, b.activity_date,
      e.title label, b.points, 'qr'::text kind
    from public.bonus_claims b
    join public.bonus_events e on e.id = b.event_id
    join roster m on m.user_id = b.user_id
    where b.challenge_id = p_challenge

    union all

    select b.user_id, 'group-' || b.activity_date::text, b.activity_date,
      'Bonus de groupe', b.points, 'group'
    from own o cross join lateral public.scoped_group_bonus_days(p_challenge,null,o.team_id) b

    union all

    select b.user_id, b.bonus_id::text || '-' || b.activity_date::text,
      b.activity_date, b.title, b.points, 'automatic'
    from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,o.team_id) b
  ), totals as (
    select d.user_id,sum(d.points) points,sum(d.points) filter(where d.wk=date_trunc('week',p_week::timestamp)::date) weekly_points
    from (select user_id,wk,points from all_breakdown union all select user_id,date_trunc('week',activity_date::timestamp)::date,points from bonus_rows) d group by d.user_id
  ), members as materialized (
    select r.user_id,r.display_name,coalesce(t.points,0) points,coalesce(t.weekly_points,0) weekly_points from roster r left join totals t on t.user_id=r.user_id
  ), weekly_bonuses as (
    select *
    from bonus_rows
    where date_trunc('week', activity_date::timestamp)::date
      = date_trunc('week', p_week::timestamp)::date
  ), shown as materialized (
    select b.id,b.title,b.threshold,b.points,b.frequency,b.starts_on,b.ends_on,
      date_trunc('week',p_week::timestamp)::date wk
    from public.automatic_bonuses b cross join own o
    where b.challenge_id=p_challenge and b.criterion='team_points' and b.enabled and b.show_team_progress
      and b.starts_on<=date_trunc('week',p_week::timestamp)::date+6
      and b.ends_on>=date_trunc('week',p_week::timestamp)::date
  ), progress_quantities as (
    -- For partial weeks use the difference in capped weekly sports scores.
    select b.id,a.user_id,a.rule_id,
      coalesce(sum(a.quantity) filter(where a.activity_date<b.starts_on),0) before_q,
      sum(a.quantity) through_q
    from shown b join public.activities a on a.challenge_id=p_challenge
      and a.activity_date>=b.wk and a.activity_date<=least(b.wk+6,b.ends_on)
    join members m on m.user_id=a.user_id
    group by b.id,a.user_id,a.rule_id
  ), progress_scores as (
    select q.id,q.user_id,sum(
      public.compute_rule_points(q.through_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
      - public.compute_rule_points(q.before_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
    ) points from progress_quantities q join public.rules r on r.id=q.rule_id group by q.id,q.user_id
  ), progress_members as (
    select b.id,m.user_id,m.display_name,coalesce(s.points,0) points,
      exists(select 1 from bonus_rows a where a.user_id=m.user_id and a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text and a.activity_date between b.wk and b.wk+6) earned,
      (b.frequency='once' and exists(select 1 from bonus_rows a where a.user_id=m.user_id and a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text and a.activity_date<b.wk)) earned_before
    from shown b cross join members m left join progress_scores s on s.id=b.id and s.user_id=m.user_id
  )
  select jsonb_build_object(
    'team_id', o.team_id,
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0),
    'bonus_progress', (select coalesce(jsonb_agg(jsonb_build_object(
      'id',b.id,'title',b.title,'threshold',b.threshold,'points',b.points,
      'frequency',b.frequency,'starts_on',b.starts_on,'ends_on',b.ends_on,
      'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'earned',m.earned,'earned_before',m.earned_before) order by m.display_name,m.user_id),'[]'::jsonb) from progress_members m where m.id=b.id)
    ) order by b.title,b.id),'[]'::jsonb) from shown b),
    'members', (
      select coalesce(jsonb_agg(
        jsonb_build_object(
          'id', m.user_id,
          'name', m.display_name,
          'points', m.points,
          'weekly_points', m.weekly_points,
          -- Retain the existing totals for older clients.
          'group_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'group'
          ), 0),
          'qr_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'qr'
          ), 0),
          'automatic_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'automatic'
          ), 0),
          'bonus_rows', (
            select coalesce(jsonb_agg(
              jsonb_build_object(
                'id', b.id,
                'label', b.label,
                'activity_date', b.activity_date,
                'points', b.points,
                'kind', b.kind
              ) order by b.activity_date desc, b.kind, b.id
            ), '[]'::jsonb)
            from weekly_bonuses b
            where b.user_id = m.user_id
          ),
          'activities', (
            select coalesce(jsonb_agg(
              jsonb_build_object(
                'rule_id', b.rule_id,
                'label', b.label,
                'unit', b.unit,
                'quantity', b.quantity,
                'points', b.points
              ) order by b.points desc, b.label
            ), '[]'::jsonb)
            from breakdown b
            where b.user_id = m.user_id
          )
        ) order by m.weekly_points desc, m.display_name, m.user_id
      ), '[]'::jsonb)
      from members m
    )
  )
  from own o
$$;
create or replace function public.my_team_timeline(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.starts_on,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as last_day
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select m.user_id,p.display_name from public.memberships m join own o on o.team_id=m.team_id join public.profiles p on p.id=m.user_id
  where m.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
  from public.activities a join members m on m.user_id=a.user_id cross join own o
  where a.challenge_id=p_challenge and a.activity_date between o.starts_on and o.last_day group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), scores as (
  select q.user_id,q.rule_id,q.wk,q.activity_date,public.compute_rule_points(q.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts
  from running q join public.rules r on r.id=q.rule_id
 ), increments as (
  select user_id,activity_date,pts-lag(pts,1,0::numeric) over(partition by user_id,rule_id,wk order by activity_date) delta from scores
 ), daily_delta as (
  select user_id,activity_date,sum(delta) delta from (select * from increments union all select b.user_id,b.activity_date,b.points from own o cross join lateral public.scoped_group_bonus_days(p_challenge,null,o.team_id) b where b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from public.bonus_claims b join members m on m.user_id=b.user_id cross join own o where b.challenge_id=p_challenge and b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,o.team_id) b where b.activity_date between o.starts_on and o.last_day) d group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
notify pgrst,'reload schema';
commit;
