-- 018: share quota computation between rankings and participant profiles.
begin;
create function public.quota_counts(p_challenge uuid,p_user uuid) returns table(user_id uuid,n bigint)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from public.activities a where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user)
 group by a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date
 )
 select q.user_id,count(*) from quantities q join public.rules r on r.id=q.rule_id
 where q.q>0 and (
 (r.full_rate_limit is not null and q.q>=r.full_rate_limit)
 or (r.weekly_points_cap is not null and public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)>=r.weekly_points_cap)
 )
 group by q.user_id
$$;
revoke execute on function public.quota_counts(uuid,uuid) from public,anon,authenticated;
create or replace function public.leaderboard_with_quotas(p_challenge uuid,p_week date,p_teams boolean)
returns table(id uuid,name text,points numeric,weekly_points numeric,activity_count bigint,weekly_activity_count bigint,quota_count bigint)
language sql stable security definer set search_path='' as $$
 with allowed as (
 select c.id from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), reached as (
 select q.* from allowed c cross join lateral public.quota_counts(c.id,null) q
 ), counts as (
 select m.user_id entity_id,coalesce(a.n,0)::bigint n
 from public.memberships m join allowed c on c.id=m.challenge_id left join reached a on a.user_id=m.user_id where not p_teams
 union all
 select m.team_id,coalesce(sum(a.n),0)::bigint
 from public.memberships m join allowed c on c.id=m.challenge_id left join reached a on a.user_id=m.user_id
 where p_teams and m.team_id is not null group by m.team_id
 )
 select l.id,l.name,l.points,l.weekly_points,l.activity_count,l.weekly_activity_count,coalesce(c.n,0)::bigint
 from public.leaderboard_details(p_challenge,p_week,p_teams) l left join counts c on c.entity_id=l.id
 order by l.points desc,l.name,l.id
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
 'quota_count',coalesce((select q.n from public.quota_counts(p_challenge,x.user_id) q where q.user_id=x.user_id),0),
 'sport_total',(select coalesce(sum(a.points),0) from sport_rows a),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',(select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b),
 'bonus_total',(select coalesce(sum(b.points),0) from bonus_rows b))
 from allowed x join public.score_members(p_challenge,p_week) s on s.user_id=x.user_id
$$;
notify pgrst,'reload schema';
commit;
