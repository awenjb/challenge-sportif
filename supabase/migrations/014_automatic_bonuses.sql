-- 014: automatic date-based bonuses.
begin;
create table public.automatic_bonuses(
 id uuid primary key default gen_random_uuid(),
 challenge_id uuid not null references public.challenges on delete cascade,
 title text not null check(length(btrim(title)) between 1 and 100),
 rule_id uuid,
 min_quantity numeric not null default 0 check(min_quantity>=0 and min_quantity<=1000000),
 points numeric not null check(points>0 and points<=1000),
 starts_on date not null,ends_on date not null check(ends_on>=starts_on),
 weekdays smallint[] not null default array[1,2,3,4,5,6,7]::smallint[] check(cardinality(weekdays) between 1 and 7 and weekdays<@array[1,2,3,4,5,6,7]::smallint[] and array_position(weekdays,null) is null),
 frequency text not null check(frequency in ('daily','once')),
 enabled boolean not null default true,
 created_at timestamptz not null default now(),
 check(rule_id is not null or min_quantity=0),
 foreign key(rule_id,challenge_id) references public.rules(id,challenge_id) on delete cascade
);
create index automatic_bonuses_challenge on public.automatic_bonuses(challenge_id);
alter table public.automatic_bonuses enable row level security;
revoke all on public.automatic_bonuses from public,anon,authenticated;

create function public.automatic_bonus_days(p_challenge uuid) returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric) language sql stable security definer set search_path='' as $$
 with eligible as (
 select b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency
 from public.automatic_bonuses b join public.activities a on a.challenge_id=b.challenge_id and (b.rule_id is null or a.rule_id=b.rule_id)
 where b.challenge_id=p_challenge and b.enabled and a.activity_date between b.starts_on and b.ends_on and extract(isodow from a.activity_date)::smallint=any(b.weekdays)
 group by b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.min_quantity
 having sum(a.quantity)>=b.min_quantity
 ), numbered as (
 select e.*,row_number() over(partition by e.id,e.user_id order by e.activity_date) rn from eligible e
 )
 select n.id,n.user_id,n.activity_date,n.title,n.points from numbered n where n.frequency='daily' or n.rn=1
$$;

create function public.admin_create_automatic_bonus(p_challenge uuid,p_title text,p_rule uuid,p_min_quantity numeric,p_points numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 insert into public.automatic_bonuses(challenge_id,title,rule_id,min_quantity,points,starts_on,ends_on,weekdays,frequency)
 values(p_challenge,btrim(p_title),p_rule,p_min_quantity,p_points,p_start,p_end,p_weekdays,p_frequency) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_automatic_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'title',p_title,'points',p_points));
 return new_id;
end$$;

create function public.admin_set_automatic_bonus_enabled(p_bonus uuid,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 update public.automatic_bonuses b set enabled=p_enabled where b.id=p_bonus and exists(select 1 from public.challenges c where c.id=b.challenge_id and not c.archived and c.status in ('draft','published'));
 if not found then raise exception 'Bonus ou édition non modifiable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_automatic_bonus_enabled',p_bonus::text,jsonb_build_object('enabled',p_enabled));
end$$;

create function public.automatic_bonus_rules(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(b)||jsonb_build_object('sport',r.label,'unit',r.unit) order by b.starts_on,b.title,b.id),'[]'::jsonb)
 from public.automatic_bonuses b join public.challenges c on c.id=b.challenge_id left join public.rules r on r.id=b.rule_id
 where b.challenge_id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin()) and (b.enabled or public.is_admin())
$$;
create or replace function public.score_members(p_challenge uuid,p_week date) returns table(user_id uuid,team_id uuid,points numeric,weekly_points numeric)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q from public.activities a where a.challenge_id=p_challenge group by 1,2,3
 ),scores as (
 select q.user_id,q.wk,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts from quantities q join public.rules r on r.id=q.rule_id
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.group_bonus_days(p_challenge) b
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.bonus_claims b where b.challenge_id=p_challenge
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.automatic_bonus_days(p_challenge) b
 )
 select m.user_id,m.team_id,coalesce(sum(s.pts),0),coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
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
  select user_id,activity_date,sum(delta) delta from (select * from increments union all select b.user_id,b.activity_date,b.points from public.group_bonus_days(p_challenge) b join members m on m.user_id=b.user_id cross join own o where b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from public.bonus_claims b join members m on m.user_id=b.user_id cross join own o where b.challenge_id=p_challenge and b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from public.automatic_bonus_days(p_challenge) b join members m on m.user_id=b.user_id cross join own o where b.activity_date between o.starts_on and o.last_day) d group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
create or replace function public.my_team_details(p_challenge uuid,p_week date) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.team_scoring,c.max_team_size from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select s.user_id,p.display_name,s.points,s.weekly_points
  from public.score_members(p_challenge,p_week) s join own o on o.team_id=s.team_id join public.profiles p on p.id=s.user_id
 ), quantities as (
  select a.user_id,a.rule_id,sum(a.quantity) quantity
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date
  group by a.user_id,a.rule_id
 ), breakdown as (
  select q.user_id,q.rule_id,r.label,r.unit,q.quantity,public.compute_rule_points(q.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from quantities q join public.rules r on r.id=q.rule_id
 )
 select jsonb_build_object('team_id',o.team_id,'mode',o.team_scoring,'max_team_size',o.max_team_size,
 'points',coalesce((select case when o.team_scoring='average' then avg(m.points) else sum(m.points) end from members m),0),
 'weekly_points',coalesce((select case when o.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end from members m),0),
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'weekly_points',m.weekly_points,'group_bonus',coalesce((select sum(b.points) from public.group_bonus_days(p_challenge) b where b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'qr_bonus',coalesce((select sum(b.points) from public.bonus_claims b where b.challenge_id=p_challenge and b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'automatic_bonus',coalesce((select sum(b.points) from public.automatic_bonus_days(p_challenge) b where b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'activities',(select coalesce(jsonb_agg(jsonb_build_object('rule_id',b.rule_id,'label',b.label,'unit',b.unit,'quantity',b.quantity,'points',b.points) order by b.points desc,b.label),'[]'::jsonb) from breakdown b where b.user_id=m.user_id)) order by m.weekly_points desc,m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), sport_rows as (
 select a.id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 from running a join public.rules r on r.id=a.rule_id
 ), bonus_rows as (
 select b.id::text as id,b.activity_date,e.title as label,b.points,'qr'::text as kind
 from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join allowed x on x.user_id=b.user_id where b.challenge_id=p_challenge
 union all
 select 'group-'||b.activity_date::text,b.activity_date,'Bonus de groupe',b.points,'group'
 from public.group_bonus_days(p_challenge) b join allowed x on x.user_id=b.user_id
 union all select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic' from public.automatic_bonus_days(p_challenge) b join allowed x on x.user_id=b.user_id
 ), rows as (
 select * from sport_rows order by activity_date desc,id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'team',x.team_name,'points',s.points,'weekly_points',s.weekly_points,
 'total',(select count(*) from sport_rows),
 'sport_total',(select coalesce(sum(a.points),0) from sport_rows a),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',(select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b),
 'bonus_total',(select coalesce(sum(b.points),0) from bonus_rows b))
 from allowed x join public.score_members(p_challenge,p_week) s on s.user_id=x.user_id
$$;
revoke execute on function public.automatic_bonus_days(uuid),public.admin_create_automatic_bonus(uuid,text,uuid,numeric,numeric,date,date,smallint[],text),public.admin_set_automatic_bonus_enabled(uuid,boolean),public.automatic_bonus_rules(uuid) from public,anon,authenticated;
grant execute on function public.admin_create_automatic_bonus(uuid,text,uuid,numeric,numeric,date,date,smallint[],text),public.admin_set_automatic_bonus_enabled(uuid,boolean),public.automatic_bonus_rules(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
