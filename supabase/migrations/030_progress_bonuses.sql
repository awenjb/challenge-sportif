-- 030: progress bonuses, preserving the existing automatic bonus pipeline.
begin;
alter table public.automatic_bonuses add column criterion text not null default 'activity'
 check(criterion in ('activity','weekly_days','streak','team_points')),
 add column threshold numeric not null default 1 check(threshold>0 and threshold<=1000000),
 add constraint progress_bonus_criterion_check check(
 criterion='activity' or (rule_id is null and min_quantity=0 and weekdays=array[1,2,3,4,5,6,7]::smallint[]
 and (criterion='team_points' or (threshold=trunc(threshold) and threshold>=1 and threshold<=case when criterion='weekly_days' then 7 else 366 end))));

create function public.admin_create_progress_bonus(p_challenge uuid,p_title text,p_criterion text,p_threshold numeric,p_points numeric,p_start date,p_end date,p_frequency text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 if p_criterion is null or p_criterion not in ('weekly_days','streak','team_points') then raise exception 'Critère inconnu';end if;
 insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
 values(p_challenge,btrim(p_title),p_criterion,p_threshold,p_points,p_start,p_end,p_frequency) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_progress_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'criterion',p_criterion,'threshold',p_threshold));
 return new_id;
end$$;
revoke execute on function public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text) from public,anon,authenticated;
grant execute on function public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text) to authenticated;

create or replace function public.automatic_bonus_days(p_challenge uuid)
returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric)
language sql stable security definer set search_path='' as $$
 with config as materialized (
 select * from public.automatic_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), ordinary as (
 select b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency
 from config b join public.activities a on a.challenge_id=p_challenge and (b.rule_id is null or a.rule_id=b.rule_id)
 where b.criterion='activity' and a.activity_date between b.starts_on and b.ends_on and extract(isodow from a.activity_date)::smallint=any(b.weekdays)
 group by b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.min_quantity having sum(a.quantity)>=b.min_quantity
 ), active_dates as (
 select distinct b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.criterion,b.threshold
 from config b join public.activities a on a.challenge_id=p_challenge and a.activity_date between b.starts_on and b.ends_on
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
 from public.activities a where a.challenge_id=p_challenge and exists(select 1 from config where criterion='team_points')
 group by 1,2,3,4
 ), running as (
 select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from sport_daily d
 ), sport_delta as (
 select d.user_id,d.activity_date,d.wk,sum(
 public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 ) points from running d join public.rules r on r.id=d.rule_id group by 1,2,3
 ), team_members as (
 select m.team_id,m.user_id,count(*) over(partition by m.team_id) team_size
 from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null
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
 from team_crossings d join config b on b.id=d.id join team_members m on m.team_id=d.team_id
 ), all_awards as (
 select * from ordinary union all select * from personal_progress union all select * from team_awards
 ), numbered as (
 select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date) rn from all_awards a
 )
 select a.id,a.user_id,a.activity_date,a.title,a.points from numbered a where a.frequency='daily' or a.rn=1
$$;

create or replace function public.automatic_bonus_rules(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (select c.id from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())),
 team_rows as materialized (select a.* from allowed x cross join lateral public.automatic_bonus_days(x.id) a join public.automatic_bonuses b on b.id=a.bonus_id and b.criterion='team_points' where a.user_id=auth.uid() and exists(select 1 from public.automatic_bonuses t where t.challenge_id=x.id and t.enabled and t.criterion='team_points'))
 select coalesce(jsonb_agg(to_jsonb(b)||jsonb_build_object('sport',r.label,'unit',r.unit,'earned_team_rows',case when b.criterion='team_points' then (select coalesce(jsonb_agg(jsonb_build_object('id',t.bonus_id::text||'-'||t.activity_date::text,'activity_date',t.activity_date,'title',t.title,'points',t.points) order by t.activity_date),'[]'::jsonb) from team_rows t where t.bonus_id=b.id) else '[]'::jsonb end) order by b.starts_on,b.title,b.id),'[]'::jsonb)
 from public.automatic_bonuses b join public.challenges c on c.id=b.challenge_id left join public.rules r on r.id=b.rule_id
 where b.challenge_id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin()) and (b.enabled or public.is_admin())
$$;

create or replace function public.activity_bonus_awards(p_challenge uuid,p_user uuid) returns table(activity_id uuid,bonus_key text,title text,points numeric) language sql stable security definer set search_path='' as $$
 with group_awards as (
 select a.id,'group-'||b.activity_date::text as bonus_key,'Bonus de groupe'::text as title,b.points
 from public.group_bonus_days(p_challenge) b join public.challenges c on c.id=p_challenge
 cross join lateral (
 select x.id from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and cardinality(x.group_member_ids)>=c.group_bonus_min_members order by x.id limit 1
 ) a where b.user_id=p_user
 ), auto_awards as (
 select a.id,b.bonus_id::text||'-'||b.activity_date::text,b.title,b.points
 from public.automatic_bonus_days(p_challenge) b join public.automatic_bonuses r on r.id=b.bonus_id
 cross join lateral (
 select q.id from (
 select x.id,sum(x.quantity) over(order by x.id rows unbounded preceding) as cumulative_q
 from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and (r.rule_id is null or x.rule_id=r.rule_id)
 ) q where q.cumulative_q>=r.min_quantity order by q.id limit 1
 ) a where b.user_id=p_user and r.criterion<>'team_points'
 )
 select * from group_awards union all select * from auto_awards
$$;

create or replace function public.featured_bonuses(p_challenge uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with allowed as (
    select c.* from public.challenges c
    where c.id = p_challenge and not c.archived
      and c.ends_on >= (now() at time zone 'America/Toronto')::date
      and public.app_active()
      and (c.status = 'published' or (c.status = 'draft' and public.is_admin()))
  ), offers as (
    select e.id, 'qr'::text kind, e.title, e.description, e.points,
      e.starts_on, e.ends_on, null::uuid rule_id, null::text sport,
      null::text unit, null::numeric min_quantity, null::smallint[] weekdays,
      'once'::text frequency, null::integer min_members, null::integer weekly_limit, null::text criterion, null::numeric threshold
    from public.bonus_events e join allowed c on c.id = e.challenge_id
    where e.featured and e.enabled
      and e.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select b.id, 'automatic', b.title, '', b.points, b.starts_on, b.ends_on,
      b.rule_id, r.label, r.unit, b.min_quantity, b.weekdays, b.frequency, null::integer, null::integer, b.criterion, b.threshold
    from public.automatic_bonuses b join allowed c on c.id = b.challenge_id
    left join public.rules r on r.id = b.rule_id
    where b.featured and b.enabled
      and b.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select c.id, 'group', 'Bonus de groupe', '', c.group_bonus_points,
      c.starts_on, c.ends_on, null::uuid, null::text, null::text,
      null::numeric, null::smallint[], 'weekly', c.group_bonus_min_members, c.group_bonus_weekly_limit, null::text, null::numeric
    from allowed c
    where c.group_bonus_featured and c.group_bonus_points > 0
  )
  select coalesce(jsonb_agg(to_jsonb(o) order by o.starts_on, o.title, o.kind, o.id), '[]'::jsonb)
  from offers o;
$$;

create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name,c.starts_on,c.ends_on as planned_end,c.group_bonus_points,c.group_bonus_weekly_limit,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as elapsed_end
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), awards as (
 select a.* from allowed x cross join lateral public.activity_bonus_awards(p_challenge,x.user_id) a
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,a.group_member_ids,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), sport_rows as (
 select a.id,a.rule_id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 ,coalesce((select jsonb_agg(jsonb_build_object('title',b.title,'points',b.points) order by b.title,b.bonus_key) from awards b where b.activity_id=a.id),'[]'::jsonb) as earned_bonuses
 from running a join public.rules r on r.id=a.rule_id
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
 from public.group_bonus_days(p_challenge) b join allowed x on x.user_id=b.user_id
 union all select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic' from public.automatic_bonus_days(p_challenge) b join allowed x on x.user_id=b.user_id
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

notify pgrst,'reload schema';
commit;
