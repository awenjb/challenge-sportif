-- 010: profiles accessible from rankings and activity counts.
-- Existing leaderboard signature is retained for older clients and admin exports.
begin;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), rows as (
 select a.id,a.activity_date,r.label,r.unit,a.quantity,cardinality(a.group_member_ids)>0 as is_group
 from public.activities a join public.rules r on r.id=a.rule_id join allowed x on x.user_id=a.user_id
 where a.challenge_id=p_challenge order by a.activity_date desc,a.id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'team',x.team_name,'points',s.points,'weekly_points',s.weekly_points,
 'total',(select count(*) from public.activities a where a.challenge_id=p_challenge and a.user_id=x.user_id),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r))
 from allowed x join public.score_members(p_challenge,p_week) s on s.user_id=x.user_id
$$;
create function public.leaderboard_details(p_challenge uuid,p_week date,p_teams boolean) returns table(id uuid,name text,points numeric,weekly_points numeric,activity_count bigint,weekly_activity_count bigint) language sql stable security definer set search_path='' as $$
 with allowed as (
 select c.id,c.team_scoring from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), totals as (
 select s.* from allowed c cross join lateral public.score_members(c.id,p_week) s
 ), counts as (
 select a.user_id,count(*) n,count(*) filter(where date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date) wn
 from public.activities a join allowed c on c.id=a.challenge_id group by a.user_id
 ), ranked as (
 select t.user_id rid,p.display_name n,t.points pts,t.weekly_points wp,coalesce(a.n,0) ac,coalesce(a.wn,0) wac from totals t join public.profiles p on p.id=t.user_id left join counts a on a.user_id=t.user_id where not p_teams
 union all
 select tm.id,tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end,coalesce(sum(a.n),0)::bigint,coalesce(sum(a.wn),0)::bigint
 from totals t join public.teams tm on tm.id=t.team_id join allowed c on c.id=tm.challenge_id left join counts a on a.user_id=t.user_id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select rid,n,pts,wp,ac,wac from ranked order by pts desc,n,rid
$$;
revoke execute on function public.leaderboard_details(uuid,date,boolean) from public,anon,authenticated;
grant execute on function public.leaderboard_details(uuid,date,boolean) to authenticated;
notify pgrst,'reload schema';
commit;
