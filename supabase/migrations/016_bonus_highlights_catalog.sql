-- 016: exact activity-level bonus indicators and token-free QR catalogue.
begin;
create function public.activity_bonus_awards(p_challenge uuid,p_user uuid) returns table(activity_id uuid,bonus_key text,title text,points numeric) language sql stable security definer set search_path='' as $$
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
 ) a where b.user_id=p_user
 )
 select * from group_awards union all select * from auto_awards
$$;
create function public.my_activity_bonus_awards(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('activity_id',a.activity_id,'title',a.title,'points',a.points) order by a.title,a.bonus_key),'[]'::jsonb)
 from public.activity_bonus_awards(p_challenge,auth.uid()) a
 where public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and (c.status<>'draft' or public.is_admin()))
$$;
create function public.qr_bonus_catalog(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'description',e.description,'points',e.points,'starts_on',e.starts_on,'ends_on',e.ends_on,
 'claimed',exists(select 1 from public.bonus_claims b where b.event_id=e.id and b.user_id=auth.uid())) order by e.starts_on,e.title,e.id),'[]'::jsonb)
 from public.bonus_events e join public.challenges c on c.id=e.challenge_id
 where e.challenge_id=p_challenge and e.enabled and e.ends_on>=(now() at time zone 'America/Toronto')::date and public.app_active()
 and (c.status='published' or (c.status='draft' and public.is_admin())) and not c.archived
$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), awards as (
 select a.* from allowed x cross join lateral public.activity_bonus_awards(p_challenge,x.user_id) a
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), sport_rows as (
 select a.id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 ,coalesce((select jsonb_agg(jsonb_build_object('title',b.title,'points',b.points) order by b.title,b.bonus_key) from awards b where b.activity_id=a.id),'[]'::jsonb) as earned_bonuses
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
revoke execute on function public.activity_bonus_awards(uuid,uuid),public.my_activity_bonus_awards(uuid),public.qr_bonus_catalog(uuid) from public,anon,authenticated;
grant execute on function public.my_activity_bonus_awards(uuid),public.qr_bonus_catalog(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
