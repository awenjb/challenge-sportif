-- 044: configurable honorary achievements, independent of the scoring system.
begin;
create table public.event_successes (
 id uuid primary key default gen_random_uuid(),
 challenge_id uuid not null references public.challenges(id) on delete cascade,
 title text not null check(length(btrim(title)) between 1 and 100),
 description text not null default '' check(length(description)<=2000),
 scope text not null check(scope in ('personal','team')),
 criterion text not null check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count')),
 rule_id uuid,
 threshold numeric not null check(threshold>0 and threshold<=1000000),
 starts_on date not null, ends_on date not null check(ends_on>=starts_on),
 weekdays smallint[] not null default array[1,2,3,4,5,6,7]::smallint[] check(cardinality(weekdays) between 1 and 7 and array_position(weekdays,null) is null and weekdays <@ array[1,2,3,4,5,6,7]::smallint[]),
 frequency text not null check(frequency in ('once','daily','weekly')),
 enabled boolean not null default true,
 icon text not null default 'trophy' check(icon in ('trophy','star','team','activity','bolt','check')),
 foreign key(rule_id,challenge_id) references public.rules(id,challenge_id) on delete cascade,
 check(criterion in ('first_activity','activity','activity_count') or rule_id is null),
 check(criterion in ('activity','sport_points') or threshold=trunc(threshold)),
 check(criterion<>'first_activity' or (threshold=1 and frequency='once')),
 check(criterion<>'weekly_days' or (threshold<=7 and frequency in ('once','weekly'))),
 check(criterion<>'streak' or (threshold<=366 and frequency='once'))
);
create index event_successes_challenge_idx on public.event_successes(challenge_id);
alter table public.event_successes enable row level security;
revoke all on public.event_successes from public,anon,authenticated;

create function public.admin_successes(p_challenge uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(s) order by s.title,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge);
end$$;
create function public.admin_save_success(p_challenge uuid,p_id uuid,p_title text,p_description text,p_scope text,p_criterion text,p_rule uuid,p_threshold numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text,p_icon text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; saved uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_start>p_end then raise exception 'Période hors de l’édition';end if;
 if p_id is null then
  insert into public.event_successes(challenge_id,title,description,scope,criterion,rule_id,threshold,starts_on,ends_on,weekdays,frequency,icon)
  values(p_challenge,btrim(p_title),coalesce(p_description,''),p_scope,p_criterion,p_rule,p_threshold,p_start,p_end,p_weekdays,p_frequency,p_icon) returning id into saved;
 else
  update public.event_successes set title=btrim(p_title),description=coalesce(p_description,''),scope=p_scope,criterion=p_criterion,rule_id=p_rule,threshold=p_threshold,starts_on=p_start,ends_on=p_end,weekdays=p_weekdays,frequency=p_frequency,icon=p_icon
  where id=p_id and challenge_id=p_challenge returning id into saved;
  if not found then raise exception 'Succès introuvable';end if;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_success',saved::text,jsonb_build_object('challenge_id',p_challenge));
 return saved;
end$$;
create function public.admin_set_success_enabled(p_challenge uuid,p_id uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 update public.event_successes set enabled=p_enabled where id=p_id and challenge_id=p_challenge;
 if not found then raise exception 'Succès introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_success_enabled',p_id::text,jsonb_build_object('challenge_id',p_challenge,'enabled',p_enabled));
end$$;
revoke execute on function public.admin_successes(uuid),public.admin_save_success(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text),public.admin_set_success_enabled(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.admin_successes(uuid),public.admin_save_success(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text),public.admin_set_success_enabled(uuid,uuid,boolean) to authenticated;

-- Evaluate only the requested member and, if required, their current team.
-- Award dates are the first date on which the criterion is satisfied in a period.
create function public.scoped_successes(p_challenge uuid,p_user uuid)
returns table(id text,activity_date date,label text,description text,scope text,icon text)
language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and (s.scope='personal' or o.team_id is not null)
 ), members as materialized (
  select m.user_id from public.memberships m cross join own o
  where m.challenge_id=p_challenge and (m.user_id=o.user_id or (m.team_id=o.team_id and exists(select 1 from config where scope='team')))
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
  select b.user_id,b.activity_date from public.bonus_claims b join members m on m.user_id=b.user_id where b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when exists(select 1 from config where scope='team' and criterion='bonus_count') and o.team_id is not null then null else p_user end,case when exists(select 1 from config where scope='team' and criterion='bonus_count') then o.team_id else null end) b
  where exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when exists(select 1 from config where scope='team' and criterion='bonus_count') and o.team_id is not null then null else p_user end,case when exists(select 1 from config where scope='team' and criterion='bonus_count') then o.team_id else null end) b
  where exists(select 1 from config where criterion='bonus_count')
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
    and (c.scope='team' or s.user_id=p_user)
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
  select x.id,x.bucket,x.activity_date from crossings x join config c on c.id=x.id where c.scope='personal' and x.user_id=p_user
  union all
  select x.id,x.bucket,max(x.activity_date) from crossings x join config c on c.id=x.id where c.scope='team' group by 1,2
  having count(*)=(select count(*) from members) and count(*)>=2
 ), ordered as (
  select a.*,row_number() over(partition by a.id order by a.activity_date,a.bucket) rn from achieved a
 )
 select c.id::text||'-'||a.bucket::text,a.activity_date,c.title,c.description,c.scope,c.icon
 from ordered a join config c on c.id=a.id where c.frequency<>'once' or a.rn=1
 order by a.activity_date desc,c.title,c.id,a.bucket
$$;
revoke execute on function public.scoped_successes(uuid,uuid) from public,anon,authenticated;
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
  'recent_successes',successes.recent,
  'honors',(select coalesce(jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.label,h.id),'[]'::jsonb) from (select * from public.scoped_successes(p_challenge,uid) order by activity_date desc,label,id limit 3) h),
  'bonus_total',successes.total,
  'team',(select jsonb_build_object('team_id',t.id,'mode',c.team_scoring,'points',t.points,'weekly_points',t.weekly_points,'rank',t.position,'team_count',t.team_count,
     'daily_points',case when active_day then t.points-t.previous_points end,'rank_change',case when active_day then t.previous_position-t.position end)
   from team_ranks t where t.id=own_team)
 ) from individuals i
 cross join lateral (
   with bonus_rows as materialized (
     select b.id::text id,b.activity_date,e.title label,b.points,'qr'::text kind
     from public.bonus_claims b join public.bonus_events e on e.id=b.event_id
     where b.challenge_id=p_challenge and b.user_id=i.id
     union all
     select 'group-'||b.activity_date::text,b.activity_date,'Bonus de groupe',b.points,'group'
     from public.scoped_group_bonus_days(p_challenge,i.id,null) b
     union all
     select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic'
     from public.scoped_automatic_bonus_days(p_challenge,i.id,null) b
   )
   select coalesce((select jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id)
     from (select * from bonus_rows order by activity_date desc,kind,id limit 3) b),'[]'::jsonb) recent,
     coalesce((select sum(points) from bonus_rows),0) total
 ) successes
 where i.id=uid
 );
end$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,coalesce(target.display_name,p.display_name) display_name,target.display_name is not null as custom_name,t.name team_name,
 (target.user_id=auth.uid() or public.is_admin() or coalesce(viewer.team_id=target.team_id,false)) as can_view_statistics,c.starts_on,c.ends_on as planned_end,c.group_bonus_points,c.group_bonus_weekly_limit,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as elapsed_end
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 left join public.memberships viewer on viewer.challenge_id=target.challenge_id and viewer.user_id=auth.uid()
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin()) and (viewer.user_id is not null or public.is_admin())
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
 select p.id,coalesce(pm.display_name,p.display_name) display_name,count(distinct a.id) as activities
 from running a cross join allowed x cross join lateral unnest(a.group_member_ids) as peer(user_id)
 join public.profiles p on p.id=peer.user_id
 left join public.memberships pm on pm.challenge_id=p_challenge and pm.user_id=p.id
 where peer.user_id<>p_user and x.can_view_statistics
 group by p.id,coalesce(pm.display_name,p.display_name)
 order by count(distinct a.id) desc,coalesce(pm.display_name,p.display_name),p.id limit 1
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
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'custom_name',case when x.user_id=auth.uid() then x.custom_name else null end,'team',x.team_name,'points',st.total+bt.total,'weekly_points',st.weekly+bt.weekly,
 'total',(select count(*) from sport_rows),
 -- Fingerprint the complete scored history, not just the current page.
 'history_version',(select md5(coalesce(string_agg(md5((case when x.can_view_statistics then to_jsonb(a) else to_jsonb(a)-'earned_bonuses' end)::text),'' order by a.activity_date desc,a.id),'')) from sport_rows a),
 'can_view_statistics',x.can_view_statistics,
 'statistics',case when x.can_view_statistics and coalesce(p_offset,0)<=0 then jsonb_build_object(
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
 'quota_count',case when x.can_view_statistics then coalesce((select q.n from public.quota_counts(p_challenge,x.user_id) q where q.user_id=x.user_id),0) else null end,
 'sport_total',st.total,
 'favorite_activity',case when x.can_view_statistics then (select jsonb_build_object('label',f.label,'points',f.points) from favorite f) else null end,
 'best_friend',(select jsonb_build_object('name',f.display_name,'activities',f.activities) from best_friend f),
 'rows',(select coalesce(jsonb_agg(case when x.can_view_statistics then to_jsonb(r) else to_jsonb(r)-'earned_bonuses' end order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b) else '[]'::jsonb end,
 'honors',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.label,h.id),'[]'::jsonb) from public.scoped_successes(p_challenge,p_user) h) else '[]'::jsonb end,
 'bonus_total',case when x.can_view_statistics then bt.total else null end)
 from allowed x cross join sport_totals st cross join bonus_totals bt
$$;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',3,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
notify pgrst,'reload schema';
commit;
