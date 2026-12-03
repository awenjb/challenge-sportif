-- 075: recap read optimization, privacy consistency and deployment contract.
begin;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare j jsonb; visible boolean; honors jsonb; catalog jsonb;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 j:=event_private.participant_profile(p_challenge,p_user,p_week,p_offset);
 if j is null then return null;end if;
 visible:=event_private.can_view_activity(p_challenge,p_user);
 -- The existing private implementation already computes these same awards
 -- for own profiles and teammates. Reuse them rather than scoring twice.
 if (j->>'can_view_statistics')::boolean is true then
  honors:=coalesce(j->'honors','[]'::jsonb);
 else
  select coalesce(jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.label,h.id),'[]'::jsonb) into honors
  from public.scoped_successes(p_challenge,p_user) h;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) into catalog
 from public.event_successes s where s.challenge_id=p_challenge and s.enabled and (p_user=auth.uid() or exists(select 1 from jsonb_array_elements(honors) h where left(h->>'id',36)=s.id::text));
 j:=j||jsonb_build_object('can_view_activities',visible,'honors',honors,'success_catalog',catalog);
 if not visible then
  j:=j||jsonb_build_object('rows','[]'::jsonb,'total',0,'history_version',null,'can_view_statistics',false,'statistics',null,'quota_count',null,'favorite_activity',null,'best_friend',null,'bonus_rows','[]'::jsonb,'bonus_total',null,'sport_total',null);
 end if;
 if p_user<>auth.uid() then j:=j||jsonb_build_object('best_friend',null);end if;
 if p_user=auth.uid() then
  j:=j||jsonb_build_object('activity_visibility',(select p.activity_visibility from public.profiles p where p.id=p_user),'success_progress',case when coalesce(p_offset,0)<=0 then event_private.success_progress(p_challenge,p_user) else null end);
 end if;
 return j;
end$$;
create or replace function public.my_sport_recap(p_challenge uuid,p_week date default null)
returns jsonb language plpgsql volatile security definer set search_path='' set jit=off as $$
declare uid uuid:=auth.uid(); e record; local_day date:=(now() at time zone 'America/Toronto')::date;
 last_day date; wk date; from_day date; to_day date; bundle jsonb; person jsonb; own_team jsonb; result jsonb;
begin
 if not public.app_active() then return null;end if;
 select c.id,c.name,c.starts_on,c.ends_on,c.status,c.archived,m.team_id into e
 from public.challenges c join public.memberships m on m.challenge_id=c.id and m.user_id=uid
 where c.id=p_challenge and c.status<>'draft';
 if not found then return null;end if;
 last_day:=least(e.ends_on,local_day);
 if p_week is null then
  if not (e.archived or e.status='closed' or e.ends_on<local_day) then return null;end if;
  from_day:=e.starts_on;to_day:=last_day;
  wk:=date_trunc('week',greatest(e.starts_on,last_day)::timestamp)::date;
 else
  wk:=date_trunc('week',p_week::timestamp)::date;
  if wk+6<e.starts_on or wk>last_day or last_day<e.starts_on then return null;end if;
  from_day:=greatest(wk,e.starts_on);to_day:=least(wk+6,last_day);
 end if;
 bundle:=public.ranking_bundle(p_challenge,wk);
 if bundle is null then return null;end if;
 select x into person from jsonb_array_elements(bundle->'individual') x where x->>'id'=uid::text;
 select x into own_team from jsonb_array_elements(bundle->'teams') x where x->>'id'=e.team_id::text;
 if person is null then return null;end if;
 with activity_rows as materialized (
  select a.rule_id,a.activity_date,a.quantity,date_trunc('week',a.activity_date::timestamp)::date monday
  from public.activities a where a.challenge_id=p_challenge and a.user_id=uid
   and (p_week is null or a.activity_date between wk-7 and wk+6)
 ),
 weekly_sport as materialized (
  select a.rule_id,a.monday,sum(a.quantity) quantity,count(*) activities,
   public.compute_rule_points(sum(a.quantity),r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from activity_rows a join public.rules r on r.id=a.rule_id and r.challenge_id=p_challenge
  group by a.rule_id,a.monday,r.id
 ),
 bonus as materialized (
  select b.activity_date,b.points from public.bonus_claims b where b.challenge_id=p_challenge and b.user_id=uid and (p_week is null or b.activity_date between wk-7 and wk+6)
  union all select b.activity_date,b.points from public.scoped_group_bonus_days(p_challenge,uid,null) b where p_week is null or b.activity_date between wk-7 and wk+6
  union all select b.activity_date,b.points from public.scoped_automatic_bonus_days(p_challenge,uid,null) b where p_week is null or b.activity_date between wk-7 and wk+6
 ),
 weeks as (
  select monday,sum(points) points from (
   select monday,points from weekly_sport
   union all select date_trunc('week',activity_date::timestamp)::date,points from bonus
  ) z group by monday
 ),
 selected_sport as (
  select s.rule_id,r.label,r.unit,sum(s.quantity) quantity,sum(s.points) points,sum(s.activities) activities
  from weekly_sport s join public.rules r on r.id=s.rule_id
  where p_week is null or s.monday=wk group by s.rule_id,r.label,r.unit
 ),
 selected_activities as (
  select * from activity_rows where activity_date between from_day and to_day
 ),
 honors as materialized (
  select h.id,h.activity_date,h.label,h.icon,h.scope,h.description
  from public.success_awards_for_view(p_challenge,uid,false) h
  where (h.user_id=uid or h.scope='team') and h.activity_date between from_day and to_day
 ),
 medals as (
  select distinct on (left(h.id,36)) left(h.id,36) id,h.label,h.icon,h.scope
  from honors h order by left(h.id,36),h.activity_date desc
 )
 select jsonb_build_object(
  'name',e.name,'starts_on',e.starts_on,'ends_on',e.ends_on,'from_day',from_day,'to_day',to_day,
  'week',case when p_week is not null then wk end,'elapsed_days',greatest(0,to_day-from_day+1),
  'points',case when p_week is null then person->'points' else person->'weekly_points' end,
  'rank',case when p_week is null then person->'total_rank' else person->'weekly_rank' end,
  'participant_count',jsonb_array_length(bundle->'individual'),
  'team_rank',case when p_week is null then own_team->'total_rank' else own_team->'weekly_rank' end,
  'team_name',own_team->'name','team_count',jsonb_array_length(bundle->'teams'),
  'sport_points',(select coalesce(sum(points),0) from selected_sport),
  'bonus_points',(select coalesce(sum(points),0) from bonus where p_week is null or activity_date between wk and wk+6),
  'activities',(select count(*) from selected_activities),
  'active_days',(select count(distinct activity_date) from selected_activities),
  'sports_count',(select count(distinct rule_id) from selected_activities),
  'success_count',(select count(*) from medals),
  'medals',(select coalesce(jsonb_agg(to_jsonb(m) order by m.label,m.id),'[]'::jsonb) from medals m),
  'active_dates',(select coalesce(jsonb_agg(d.activity_date order by d.activity_date),'[]'::jsonb) from (select distinct activity_date from selected_activities) d),
  'sports',(select coalesce(jsonb_agg(to_jsonb(s) order by s.points desc,s.label,s.rule_id),'[]'::jsonb) from selected_sport s),
  'previous_points',case when p_week is not null and wk>date_trunc('week',e.starts_on::timestamp)::date then coalesce((select points from weeks where monday=wk-7),0) end,
  'best_week',case when p_week is null then (select to_jsonb(w) from weeks w order by points desc,monday limit 1) end,
  'event_totals',case when p_week is null then jsonb_build_object(
    'individual_points',(select coalesce(sum((x->>'points')::numeric),0) from jsonb_array_elements(bundle->'individual') x),
    'active_participants',(select count(distinct a.user_id) from public.activities a where a.challenge_id=p_challenge),
    'activities',(select count(*) from public.activities a where a.challenge_id=p_challenge)
  ) end
 ) into result;
 return result;
end$$;
-- A public, data-free compatibility probe. The deployment must not publish
-- a privacy interface before its server-side protections are installed.
create or replace function public.release_schema_version() returns integer
language sql stable security invoker set search_path='' as $$ select 75 $$;
revoke all on function public.release_schema_version() from public,anon,authenticated;
grant execute on function public.release_schema_version() to anon,authenticated;
notify pgrst,'reload schema';
commit;
