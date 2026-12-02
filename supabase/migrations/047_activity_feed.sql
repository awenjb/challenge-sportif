-- 047: six recent entries for the current member and their current team.
begin;
-- No invented timestamp for rows created before this migration.
alter table public.activities add column if not exists submitted_at timestamptz;
create or replace function public.activity_submission_timestamp() returns trigger
language plpgsql set search_path='' as $$
begin
 if tg_op='INSERT' then new.submitted_at=clock_timestamp();else new.submitted_at=old.submitted_at;end if;
 return new;
end$$;
revoke execute on function public.activity_submission_timestamp() from public,anon,authenticated;
drop trigger if exists activity_submission_timestamp on public.activities;
create trigger activity_submission_timestamp before insert or update on public.activities for each row execute function public.activity_submission_timestamp();
create index if not exists activities_submission_idx on public.activities(challenge_id,user_id,submitted_at desc);

-- Share the existing evaluator; calculate the team and all personal awards
-- in one pass for the feed instead of calling it separately for every member.
create or replace function public.success_awards_for_view(p_challenge uuid,p_user uuid,p_include_peers boolean)
returns table(id text,activity_date date,label text,description text,scope text,icon text,user_id uuid)
language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and (s.scope='personal' or o.team_id is not null)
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
  select b.user_id,b.activity_date from public.bonus_claims b join members m on m.user_id=b.user_id where b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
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
revoke execute on function public.success_awards_for_view(uuid,uuid,boolean) from public,anon,authenticated;
create or replace function public.scoped_successes(p_challenge uuid,p_user uuid)
returns table(id text,activity_date date,label text,description text,scope text,icon text)
language sql stable security definer set search_path='' as $$
 select a.id,a.activity_date,a.label,a.description,a.scope,a.icon
 from public.success_awards_for_view(p_challenge,p_user,false) a
$$;
revoke execute on function public.scoped_successes(uuid,uuid) from public,anon,authenticated;

create or replace function public.scoped_activity_feed(p_challenge uuid,p_user uuid)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id,t.name team_name
  from public.memberships m left join public.teams t on t.id=m.team_id and t.challenge_id=m.challenge_id
  where m.challenge_id=p_challenge and m.user_id=p_user
 ), members as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name
  from own o join public.memberships m on m.challenge_id=p_challenge and (m.user_id=o.user_id or m.team_id=o.team_id)
  join public.profiles p on p.id=m.user_id
 ), honors as materialized (
  select * from public.success_awards_for_view(p_challenge,p_user,true)
 ), auto_days as materialized (
  select b.*,r.criterion from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b
  join public.automatic_bonuses r on r.id=b.bonus_id
 ), entries as (
  select 'activity:'||a.id::text id,'activity'::text kind,m.user_id,null::uuid team_id,m.name actor,r.label,
   a.activity_date,a.submitted_at occurred_at,a.quantity,r.unit,null::numeric points,null::text icon
  from members m join public.activities a on a.challenge_id=p_challenge and a.user_id=m.user_id join public.rules r on r.id=a.rule_id
  union all
  select 'qr:'||b.id::text,'bonus',m.user_id,null::uuid,m.name,e.title,b.activity_date,b.claimed_at,null::numeric,null::text,b.points,'bolt'
  from members m join public.bonus_claims b on b.challenge_id=p_challenge and b.user_id=m.user_id join public.bonus_events e on e.id=b.event_id
  union all
  select 'group:'||m.user_id::text||':'||b.activity_date::text,'bonus',m.user_id,null::uuid,m.name,'Bonus de groupe',b.activity_date,null::timestamptz,null::numeric,null::text,b.points,'team'
  from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b join members m on m.user_id=b.user_id
  union all
  select 'auto:'||m.user_id::text||':'||b.bonus_id::text||':'||b.activity_date::text,'bonus',m.user_id,null::uuid,m.name,b.title,b.activity_date,null::timestamptz,null::numeric,null::text,b.points,'bolt'
  from auto_days b join members m on m.user_id=b.user_id where b.criterion<>'team_points'
  union all
  select distinct 'team-bonus:'||o.team_id::text||':'||b.bonus_id::text||':'||b.activity_date::text,'team_bonus',null::uuid,o.team_id,o.team_name,b.title,b.activity_date,null::timestamptz,null::numeric,null::text,b.points,'team'
  from auto_days b cross join own o where b.criterion='team_points' and o.team_id is not null
  union all
  select 'honor:'||m.user_id::text||':'||h.id,'honor',m.user_id,null::uuid,m.name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h join members m on m.user_id=h.user_id where h.scope='personal'
  union all
  select 'team-honor:'||o.team_id::text||':'||h.id,'team_honor',null::uuid,o.team_id,o.team_name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h cross join own o where h.scope='team' and o.team_id is not null
 ), ordered as (
  -- Date-only entries have no exact time. Sort at the start of their
  -- known calendar day; never expose a fabricated timestamp.
  select e.*,coalesce(e.occurred_at,e.activity_date::timestamp at time zone 'America/Toronto') sort_at,
   case e.kind when 'team_honor' then 0 when 'team_bonus' then 1 when 'honor' then 2 when 'bonus' then 3 else 4 end sort_kind
  from entries e order by sort_at desc,sort_kind,id limit 6
 )
 select jsonb_build_object(
  'entries',coalesce((select jsonb_agg(to_jsonb(e)-'sort_at'-'sort_kind' order by e.sort_at desc,e.sort_kind,e.id) from ordered e),'[]'::jsonb),
  'honors',coalesce((select jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.label,h.id) from
   (select * from honors where user_id=p_user or scope='team' order by activity_date desc,label,id limit 3) h),'[]'::jsonb)
 )
$$;
revoke execute on function public.scoped_activity_feed(uuid,uuid) from public,anon,authenticated;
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
  'honors',feed.data->'honors',
  'activity_feed',feed.data->'entries',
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
 cross join lateral (select public.scoped_activity_feed(p_challenge,i.id) data) feed
 where i.id=uid
 );
end$$;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',4,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'submitted_at',a.submitted_at,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
notify pgrst,'reload schema';
commit;
