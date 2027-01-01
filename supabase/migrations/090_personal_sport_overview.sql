-- 090: private, cross-event personal sports overview. Aggregate on the server:
-- never return other people's declarations or download the complete history.
begin;
create or replace function public.my_sport_overview() returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare uid uuid:=auth.uid(); day date:=(now() at time zone 'America/Toronto')::date; result jsonb;
begin
 if uid is null or not public.app_active() then
  raise exception 'Accès refusé' using errcode='42501';
 end if;
 with events as materialized (
  select c.id,c.name,c.event_type,c.starts_on,c.ends_on,c.status,c.archived
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=uid and c.status<>'draft'
 ), classic as materialized (
  select * from events where event_type='challenge'
 ), programs as materialized (
  select * from events where event_type='program'
 ), acts as materialized (
  select a.challenge_id,a.rule_id,a.activity_date,a.quantity,r.label sport,r.unit
  from classic c join public.activities a on a.challenge_id=c.id and a.user_id=uid
  join public.rules r on r.id=a.rule_id and r.challenge_id=c.id
  where a.activity_date<=day
 ), due as materialized (
  -- Same definition as training_private.results, with only this member's
  -- declaration. Future, cancelled and rest sessions never affect adherence.
  select s.challenge_id,s.session_date,s.sport,s.unit,a.quantity,s.target,
   least(1::numeric,coalesce(a.quantity,0)/s.target) progress
  from programs c join public.program_sessions s on s.challenge_id=c.id
  left join public.program_activities a on a.session_id=s.id and a.challenge_id=s.challenge_id and a.user_id=uid
  where not s.is_rest and not s.cancelled and s.session_date<=day
 ), declarations as materialized (
  select challenge_id,activity_date d,sport,unit,quantity,'challenge'::text kind from acts
  union all
  select challenge_id,session_date,sport,unit,quantity,'program' from due where quantity is not null
 ), monthly_activity as (
  select date_trunc('month',d::timestamp)::date as "month",
   count(*) filter(where kind='challenge') activities,
   count(*) filter(where kind='program') declarations,count(distinct d) active_days
  from declarations group by 1
 ), monthly_program as (
  select date_trunc('month',session_date::timestamp)::date as "month",
   count(*) planned,count(*) filter(where progress=1) completed,
   count(*) filter(where progress>0 and progress<1) partial,sum(progress) earned
  from due group by 1
 ), honors as materialized (
  select c.id challenge_id,c.name event_name,h.id,h.activity_date,h.label,h.scope,h.icon
  from classic c cross join lateral public.scoped_successes(c.id,uid) h
  where h.activity_date<=day
 ), monthly_honors as (
  select date_trunc('month',activity_date::timestamp)::date as "month",count(*) successes from honors group by 1
 ), months as (
  select "month" from monthly_activity union select "month" from monthly_program union select "month" from monthly_honors
 ), monthly as (
  select m."month",coalesce(a.activities,0) activities,coalesce(a.declarations,0) declarations,
   coalesce(a.active_days,0) active_days,coalesce(p.planned,0) planned,
   coalesce(p.completed,0) completed,coalesce(p.partial,0) partial,coalesce(p.earned,0) earned,
   coalesce(h.successes,0) successes
  from months m left join monthly_activity a using("month")
  left join monthly_program p using("month") left join monthly_honors h using("month")
 ), sports as (
  -- Group matching labels/units only; never add minutes to kilometres or
  -- assume one declaration across two events represents a unique workout.
  select date_trunc('month',d::timestamp)::date as "month",kind,
   min(btrim(sport)) sport,min(btrim(unit)) unit,count(*) declarations,sum(quantity) quantity
  from declarations group by 1,kind,lower(btrim(sport)),lower(btrim(unit))
 ), quantities as (
  select challenge_id,rule_id,date_trunc('week',activity_date::timestamp)::date wk,sum(quantity) q
  from acts group by 1,2,3
 ), scores as (
  select q.challenge_id,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,
   r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from quantities q join public.rules r on r.id=q.rule_id
  union all
  select c.id,b.points from classic c join public.bonus_claims b on b.challenge_id=c.id and b.user_id=uid
  union all
  select c.id,b.points from classic c cross join lateral public.scoped_group_bonus_days(c.id,uid,null) b
  union all
  select c.id,b.points from classic c cross join lateral public.scoped_automatic_bonus_days(c.id,uid,null) b
 ), event_scores as (select challenge_id,sum(points) points from scores group by 1),
 event_acts as (select challenge_id,count(*) activities from acts group by 1),
 event_honors as (select challenge_id,count(*) successes from honors group by 1),
 event_program as (
  select challenge_id,count(*) planned,count(*) filter(where progress=1) completed,
   count(*) filter(where progress>0 and progress<1) partial,sum(progress) earned
  from due group by 1
 ), event_stats as (
  select e.*,coalesce(a.activities,0) activities,
   case when e.event_type='challenge' then coalesce(s.points,0) end points,
   coalesce(h.successes,0) successes,coalesce(p.planned,0) planned,coalesce(p.completed,0) completed,
   coalesce(p.partial,0) partial,coalesce(p.earned,0) earned
  from events e left join event_acts a on a.challenge_id=e.id left join event_scores s on s.challenge_id=e.id
  left join event_honors h on h.challenge_id=e.id left join event_program p on p.challenge_id=e.id
 )
 select jsonb_build_object(
  'today',day,
  'months',coalesce((select jsonb_agg(to_jsonb(m) order by m."month") from monthly m),'[]'::jsonb),
  'sports',coalesce((select jsonb_agg(to_jsonb(s) order by s."month",s.kind,s.sport,s.unit) from sports s),'[]'::jsonb),
  'events',coalesce((select jsonb_agg(to_jsonb(e) order by e.starts_on desc,e.id) from event_stats e),'[]'::jsonb),
  'recent_successes',coalesce((select jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.challenge_id,h.id)
   from (select * from honors order by activity_date desc,challenge_id,id limit 8) h),'[]'::jsonb)
 ) into result;
 return result;
end$$;
revoke all on function public.my_sport_overview() from public,anon,authenticated;
grant execute on function public.my_sport_overview() to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 90 $$;
notify pgrst,'reload schema';
commit;
