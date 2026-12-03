-- 054: independent collective bonus points, never credited to individual scores.
begin;
create table if not exists public.collective_bonuses (
 id uuid primary key default gen_random_uuid(),
 challenge_id uuid not null references public.challenges(id) on delete cascade,
 title text not null check(length(btrim(title)) between 1 and 100),
 description text not null default '' check(length(description)<=2000),
 criterion text not null check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count')),
 rule_id uuid,
 threshold numeric not null check(threshold>0 and threshold<=1000000),
 points numeric not null check(points>0 and points<=1000),
 starts_on date not null, ends_on date not null check(ends_on>=starts_on),
 weekdays smallint[] not null default array[1,2,3,4,5,6,7]::smallint[] check(cardinality(weekdays) between 1 and 7 and array_position(weekdays,null) is null and weekdays <@ array[1,2,3,4,5,6,7]::smallint[]),
 frequency text not null check(frequency in ('once','daily','weekly')),
 enabled boolean not null default true,
 visible boolean not null default true,
 foreign key(rule_id,challenge_id) references public.rules(id,challenge_id) on delete cascade,
 check(criterion in ('first_activity','activity','activity_count') or rule_id is null),
 check(criterion='sport_points' or (criterion='activity' and rule_id is not null) or threshold=trunc(threshold)),
 check(criterion<>'first_activity' or (threshold=1 and frequency='once')),
 check(criterion<>'weekly_days' or (threshold<=7 and frequency in ('once','weekly'))),
 check(criterion<>'streak' or (threshold<=366 and frequency='once'))
);
create index if not exists collective_bonuses_challenge_idx on public.collective_bonuses(challenge_id) where enabled;
alter table public.collective_bonuses enable row level security;
revoke all on public.collective_bonuses from public,anon,authenticated;
create or replace function public.admin_collective_bonuses(p_challenge uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(b) order by b.title,b.id),'[]'::jsonb) from public.collective_bonuses b where b.challenge_id=p_challenge);
end$$;
create or replace function public.admin_save_collective_bonus(p_challenge uuid,p_id uuid,p_title text,p_description text,p_criterion text,p_rule uuid,p_threshold numeric,p_points numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text,p_visible boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; saved uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_start>p_end then raise exception 'Période hors de l’édition';end if;
 if p_id is null then
  insert into public.collective_bonuses(challenge_id,title,description,criterion,rule_id,threshold,points,starts_on,ends_on,weekdays,frequency,visible)
  values(p_challenge,btrim(p_title),coalesce(p_description,''),p_criterion,p_rule,p_threshold,p_points,p_start,p_end,p_weekdays,p_frequency,p_visible) returning id into saved;
 else
  update public.collective_bonuses set title=btrim(p_title),description=coalesce(p_description,''),criterion=p_criterion,rule_id=p_rule,threshold=p_threshold,points=p_points,starts_on=p_start,ends_on=p_end,weekdays=p_weekdays,frequency=p_frequency,visible=p_visible
  where id=p_id and challenge_id=p_challenge returning id into saved;
  if not found then raise exception 'Bonus collectif introuvable';end if;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_collective_bonus',saved::text,jsonb_build_object('challenge_id',p_challenge));
 return saved;
end$$;
create or replace function public.admin_set_collective_bonus_enabled(p_challenge uuid,p_id uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 update public.collective_bonuses set enabled=p_enabled where id=p_id and challenge_id=p_challenge;
 if not found then raise exception 'Bonus collectif introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_collective_bonus_enabled',p_id::text,jsonb_build_object('challenge_id',p_challenge,'enabled',p_enabled));
end$$;
revoke execute on function public.admin_collective_bonuses(uuid),public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean),public.admin_set_collective_bonus_enabled(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.admin_collective_bonuses(uuid),public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean),public.admin_set_collective_bonus_enabled(uuid,uuid,boolean) to authenticated;

-- Per-member maximum and first crossing, by common calendar bucket.
-- Scope is internal only. Existing personal bonuses and successes do not use these points.
create or replace function public.collective_bonus_evaluation(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,user_id uuid,bucket date,progress numeric,reached_on date)
language sql stable security definer set search_path='' set jit=off as $$
 with config as materialized (
  select b.* from public.collective_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), roster as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null
   and (p_team is null or m.team_id=p_team) and exists(select 1 from config)
 ), acts as materialized (
  select a.user_id,m.team_id,a.rule_id,a.activity_date,a.quantity,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join roster m on m.user_id=a.user_id where a.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.team_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('sport_points','quota_count')) group by 1,2,3,4,5
 ), running as (
  select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
   public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.team_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where (s.full_rate_limit is not null and s.cumulative_q>=s.full_rate_limit) or (s.weekly_points_cap is not null and s.pts>=s.weekly_points_cap)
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
 )
 select x.id,x.team_id,x.user_id,x.bucket,max(x.total),min(x.activity_date) filter(where x.total>=c.threshold)
 from combined x join config c on c.id=x.id group by x.id,x.team_id,x.user_id,x.bucket
$$;
create or replace function public.collective_bonus_awards(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,bucket date,activity_date date,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with sizes as (
  select m.team_id,count(*) n from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null and (p_team is null or m.team_id=p_team) group by m.team_id
 ), achieved as (
  select e.bonus_id,e.team_id,e.bucket,max(e.reached_on) activity_date
  from public.collective_bonus_evaluation(p_challenge,p_team) e join sizes s on s.team_id=e.team_id
  where e.reached_on is not null group by e.bonus_id,e.team_id,e.bucket,s.n having count(*)=s.n and s.n>=2
 ), ranked as (
  select a.*,row_number() over(partition by a.bonus_id,a.team_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select a.bonus_id,a.team_id,a.bucket,a.activity_date,c.points from ranked a join public.collective_bonuses c on c.id=a.bonus_id
 where c.frequency<>'once' or a.rn=1
$$;
create or replace function public.collective_bonus_totals(p_challenge uuid,p_week date,p_team uuid)
returns table(team_id uuid,points numeric,weekly_points numeric,previous_points numeric)
language sql stable security definer set search_path='' as $$
 select a.team_id,sum(a.points),coalesce(sum(a.points) filter(where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),0),
 coalesce(sum(a.points) filter(where a.activity_date<(now() at time zone 'America/Toronto')::date),0)
 from public.collective_bonus_awards(p_challenge,p_team) a group by a.team_id
$$;
-- Cards include zero-progress members and empty future buckets of the selected week.
create or replace function public.collective_bonus_cards(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with wk as (select date_trunc('week',p_week::timestamp)::date d),
 roster as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge and m.team_id=p_team
 ), config as materialized (
  select b.*,r.label sport,r.unit from public.collective_bonuses b left join public.rules r on r.id=b.rule_id where b.challenge_id=p_challenge and b.enabled and b.visible
 ), progress as materialized (
  select * from public.collective_bonus_evaluation(p_challenge,p_team)
 ), achieved as (
  select e.bonus_id,e.bucket,max(e.reached_on) activity_date from progress e where e.reached_on is not null
  group by e.bonus_id,e.bucket having count(*)=(select count(*) from roster) and count(*)>=2
 ), ranked as (
  select a.*,row_number() over(partition by a.bonus_id order by a.activity_date,a.bucket) rn from achieved a
 ), awards as materialized (
  select a.* from ranked a join config c on c.id=a.bonus_id where c.frequency<>'once' or a.rn=1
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
  'starts_on',c.starts_on,'ends_on',c.ends_on,'weekdays',c.weekdays,'sport',c.sport,'unit',c.unit,'earned_on',a.activity_date,
  'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.name,'progress',coalesce(e.progress,0),'complete',e.reached_on is not null) order by m.name,m.user_id),'[]'::jsonb)
   from roster m left join progress e on e.bonus_id=c.id and e.bucket=s.bucket and e.user_id=m.user_id)
 ) order by (a.activity_date is not null),c.title,s.bucket,c.id),'[]'::jsonb)
 from slots s join config c on c.id=s.id left join awards a on a.bonus_id=s.id and a.bucket=s.bucket
$$;
revoke execute on function public.collective_bonus_evaluation(uuid,uuid),public.collective_bonus_awards(uuid,uuid),public.collective_bonus_totals(uuid,date,uuid),public.collective_bonus_cards(uuid,uuid,date) from public,anon,authenticated;


create or replace function public.ranking_bundle(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare mode text; rows jsonb;
begin
  select c.team_scoring into mode from public.challenges c
  where c.id = p_challenge and public.app_active()
    and (c.status <> 'draft' or public.is_admin());
  if not found then return null; end if;
  rows := public.cached_ranking_members(p_challenge, p_week);
  return (
    with members as (
      select * from jsonb_to_recordset(rows) as m(
        id uuid, team_id uuid, points numeric, weekly_points numeric,
        activity_count bigint, weekly_activity_count bigint, quota_count bigint
      )
    ), individuals as (
      select m.id, coalesce(e.display_name,p.display_name) name, m.points, m.weekly_points,
        m.activity_count, m.weekly_activity_count, m.quota_count
      from members m join public.profiles p on p.id = m.id join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id
    ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,p_week,null)), teams as (
      select t.id, t.name,
        (case when mode = 'average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
        (case when mode = 'average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points,
        sum(m.activity_count)::bigint activity_count,
        sum(m.weekly_activity_count)::bigint weekly_activity_count,
        sum(m.quota_count)::bigint quota_count
      from members m join public.teams t on t.id = m.team_id and t.challenge_id = p_challenge
      left join collective b on b.team_id=t.id
      group by t.id, t.name
    )
    select jsonb_build_object(
      'individual', (select coalesce(jsonb_agg(to_jsonb(i) order by i.points desc, i.name, i.id), '[]'::jsonb) from individuals i),
      'teams', (select coalesce(jsonb_agg(to_jsonb(t) order by t.points desc, t.name, t.id), '[]'::jsonb) from teams t)
    )
  );
end;
$$;

create or replace function public.my_dashboard_summary(p_challenge uuid,p_week date)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare c public.challenges%rowtype; own_team uuid; rows jsonb; uid uuid:=auth.uid(); active_day boolean; feed_data jsonb;
begin
 select ch.* into c from public.challenges ch join public.memberships m on m.challenge_id=ch.id
 where ch.id=p_challenge and m.user_id=uid and public.app_active() and (ch.status<>'draft' or public.can_manage_event(ch.id));
 if not found then return null;end if;
 select m.team_id into own_team from public.memberships m where m.challenge_id=p_challenge and m.user_id=uid;
 active_day:=c.status='published' and not c.archived and (now() at time zone 'America/Toronto')::date between c.starts_on and c.ends_on;
 rows:=public.cached_ranking_members(p_challenge,p_week);
 feed_data:=public.scoped_activity_feed(p_challenge,uid);
 return (
 with members as materialized (
   select m.*,coalesce(e.display_name,p.display_name) name
   from jsonb_to_recordset(rows) as m(id uuid,team_id uuid,points numeric,previous_points numeric,weekly_points numeric,quota_count bigint)
   join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id join public.profiles p on p.id=m.id
 ), individuals as (
   select m.*,row_number() over(order by points desc,name,id) position,
    row_number() over(order by previous_points desc,name,id) previous_position,count(*) over() participant_count from members m
 ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,p_week,null)), team_scores as (
   select t.id,t.name,(case when c.team_scoring='average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
     (case when c.team_scoring='average' then avg(m.previous_points) else sum(m.previous_points) end)+coalesce(max(b.previous_points),0) previous_points,
     (case when c.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points
   from members m join public.teams t on t.id=m.team_id and t.challenge_id=p_challenge left join collective b on b.team_id=t.id group by t.id,t.name
 ), team_ranks as (
   select t.*,row_number() over(order by points desc,name,id) position,
     row_number() over(order by previous_points desc,name,id) previous_position,count(*) over() team_count from team_scores t
 )
 select jsonb_build_object(
  'quota_count',i.quota_count,'points',i.points,'rank',i.position,'participant_count',i.participant_count,
  'daily_points',case when active_day then i.points-i.previous_points end,
  'rank_change',case when active_day then i.previous_position-i.position end,
  'featured_bonuses',public.featured_bonuses(p_challenge),
  'recent_successes',feed_data->'recent_successes',
  'honors',feed_data->'honors',
  'activity_feed',feed_data->'entries',
  'bonus_total',feed_data->'bonus_total',
  'team',(select jsonb_build_object('team_id',t.id,'mode',c.team_scoring,'points',t.points,'weekly_points',t.weekly_points,'rank',t.position,'team_count',t.team_count,
     'daily_points',case when active_day then t.points-t.previous_points end,'rank_change',case when active_day then t.previous_position-t.position end)
   from team_ranks t where t.id=own_team)
 ) from individuals i
 where i.id=uid
 );
end$$;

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
    select m.team_id, c.team_scoring, c.max_team_size,c.starts_on,c.ends_on
    from public.memberships m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = auth.uid()
      and m.challenge_id = p_challenge
      and m.team_id is not null
      and public.app_active()
      and (c.status <> 'draft' or public.is_admin())
  ), roster as materialized (
    select m.user_id,coalesce(m.display_name,p.display_name) display_name from own o join public.memberships m on m.team_id=o.team_id and m.challenge_id=p_challenge
    join public.profiles p on p.id=m.user_id
  ), activity_rows as materialized (
    select a.user_id,a.rule_id,a.activity_date,a.quantity from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from activity_rows a group by 1,2,3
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
  ), bonus_rows as materialized (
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
  , collective_awards as materialized (select a.* from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a), week_totals as (
    select wk,sum(sport) sport_points,sum(bonus) bonus_points from (
      select wk,points sport,0::numeric bonus from all_breakdown
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points from bonus_rows
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points from collective_awards
    ) x group by wk
  ), team_honors as materialized (
    select h.* from own o cross join lateral public.success_awards_from_bonuses(p_challenge,auth.uid(),true,
      (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b)) h
    where h.scope='team'
  )
  select jsonb_build_object(
    'team_id', o.team_id,
    'collective_bonus_points',(select coalesce(sum(a.points),0) from collective_awards a),
    'collective_weekly_points',(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'collective_bonuses',public.collective_bonus_cards(p_challenge,o.team_id,p_week),
    'activity_count',(select count(*) from activity_rows),
    'active_days',(select count(distinct activity_date) from activity_rows),
    'sports_count',(select count(distinct rule_id) from activity_rows),
    'weekly_totals',(select coalesce(jsonb_agg(jsonb_build_object('week',w.wk,'sport_points',coalesce(t.sport_points,0),'bonus_points',coalesce(t.bonus_points,0)) order by w.wk),'[]'::jsonb)
       from (select generate_series(date_trunc('week',o.starts_on::timestamp),date_trunc('week',o.ends_on::timestamp),interval '7 days')::date wk) w
       left join week_totals t on t.wk=w.wk),
    'honors',(select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.id),'[]'::jsonb) from team_honors h),
    'success_catalog',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled and s.scope='team'),
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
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

create or replace function public.admin_panel_snapshot(p_challenge uuid,p_week date,p_section text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.challenges%rowtype; result jsonb;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_section is null or p_section not in ('scores','activities','rules') then raise exception 'Section inconnue';end if;
 select * into c from public.challenges where id=p_challenge;
 if not found then raise exception 'Édition introuvable';end if;
 result:=jsonb_build_object('challenge',to_jsonb(c),
 'rules',coalesce((select jsonb_agg(to_jsonb(r) order by r.sort_order,r.label,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb),
 'teams','[]'::jsonb,'members','[]'::jsonb,'activity_count',0,'individual','[]'::jsonb,'team_ranks','[]'::jsonb);
 if p_section='rules' then return result;end if;
 if p_section='activities' then
   return result||jsonb_build_object('members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'team_id',m.team_id,'display_name',coalesce(m.display_name,p.display_name),'suspended',p.suspended) order by coalesce(m.display_name,p.display_name),m.user_id) from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=c.id),'[]'::jsonb));
 end if;
 -- The expensive scoring function runs once; all three aggregates use the same rows.
 return result||(
 with members as materialized (
   select s.*,coalesce(m.display_name,p.display_name) display_name,p.suspended from public.score_members(c.id,p_week) s join public.profiles p on p.id=s.user_id join public.memberships m on m.challenge_id=c.id and m.user_id=s.user_id
 ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,p_week,null)), team_ranks as (
   select t.name,(case when c.team_scoring='average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
   (case when c.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points
   from members m join public.teams t on t.id=m.team_id and t.challenge_id=c.id left join collective b on b.team_id=t.id group by t.id,t.name
 )
 select jsonb_build_object(
 'teams',coalesce((select jsonb_agg(to_jsonb(t) order by t.name,t.id) from public.teams t where t.challenge_id=c.id),'[]'::jsonb),
 'members',coalesce((select jsonb_agg(to_jsonb(m) order by m.display_name,m.user_id) from members m),'[]'::jsonb),
 'activity_count',(select count(*) from public.activities a where a.challenge_id=c.id),
 'individual',coalesce((select jsonb_agg(jsonb_build_object('name',m.display_name,'points',m.points,'weekly_points',m.weekly_points) order by m.points desc,m.display_name,m.user_id) from members m),'[]'::jsonb),
 'team_ranks',coalesce((select jsonb_agg(to_jsonb(t) order by t.points desc,t.name) from team_ranks t),'[]'::jsonb))
 );
end$$;

create or replace function public.leaderboard(p_challenge uuid,p_week date,p_teams boolean) returns table(name text,points numeric,weekly_points numeric) language sql stable security definer set search_path='' as $$
 with totals as(select * from public.score_members(p_challenge,p_week)),
 collective as materialized (select * from public.collective_bonus_totals(p_challenge,p_week,null) where p_teams), ranked as(
 select coalesce(m.display_name,p.display_name) n,t.points pts,t.weekly_points wp from totals t join public.profiles p on p.id=t.user_id join public.memberships m on m.challenge_id=p_challenge and m.user_id=t.user_id where not p_teams
 union all
 select tm.name,(case when c.team_scoring='average' then avg(t.points) else sum(t.points) end)+coalesce(max(b.points),0),(case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end)+coalesce(max(b.weekly_points),0)
 from totals t join public.teams tm on tm.id=t.team_id join public.challenges c on c.id=tm.challenge_id left join collective b on b.team_id=tm.id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select n,pts,wp from ranked where public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and (c.status<>'draft' or public.can_manage_event(p_challenge))) order by pts desc,n
$$;

create or replace function public.leaderboard_details(p_challenge uuid,p_week date,p_teams boolean) returns table(id uuid,name text,points numeric,weekly_points numeric,activity_count bigint,weekly_activity_count bigint) language sql stable security definer set search_path='' as $$
 with allowed as (
 select c.id,c.team_scoring from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), totals as (
 select s.* from allowed c cross join lateral public.score_members(c.id,p_week) s
 ), counts as (
 select a.user_id,count(*) n,count(*) filter(where date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date) wn
 from (select user_id,challenge_id,activity_date from public.activities union all select user_id,challenge_id,activity_date from public.bonus_claims) a join allowed c on c.id=a.challenge_id group by a.user_id
 ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,p_week,null) where p_teams), ranked as (
 select t.user_id rid,coalesce(m.display_name,p.display_name) n,t.points pts,t.weekly_points wp,coalesce(a.n,0) ac,coalesce(a.wn,0) wac from totals t join public.profiles p on p.id=t.user_id join public.memberships m on m.challenge_id=p_challenge and m.user_id=t.user_id left join counts a on a.user_id=t.user_id where not p_teams
 union all
 select tm.id,tm.name,(case when c.team_scoring='average' then avg(t.points) else sum(t.points) end)+coalesce(max(b.points),0),(case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end)+coalesce(max(b.weekly_points),0),coalesce(sum(a.n),0)::bigint,coalesce(sum(a.wn),0)::bigint
 from totals t join public.teams tm on tm.id=t.team_id join allowed c on c.id=tm.challenge_id left join counts a on a.user_id=t.user_id left join collective b on b.team_id=tm.id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select rid,n,pts,wp,ac,wac from ranked order by pts desc,n,rid
$$;

notify pgrst,'reload schema';
commit;
