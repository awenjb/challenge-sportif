-- 007: public home configuration and private team score timeline. Apply after 006.
begin;
create table public.site_home (
 id integer primary key default 1 check(id=1),
 title text not null check(length(trim(title)) between 1 and 120),
 body text not null default '' check(length(body)<=12000),
 youtube_id text check(youtube_id is null or youtube_id ~ '^[A-Za-z0-9_-]{11}$')
);
insert into public.site_home(id,title,body) values(1,'Chaque effort compte.','Bienvenue sur ZeChallenge sportif ! Relève des défis sportifs, accumule des points et partage tes efforts avec ton équipe.');
alter table public.site_home enable row level security;
revoke all on public.site_home from public,anon,authenticated;
create function public.get_site_home() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('title',title,'body',body,'youtube_id',youtube_id) from public.site_home where id=1
$$;
create function public.admin_save_site_home(p_title text,p_body text,p_youtube_id text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 update public.site_home set title=trim(p_title),body=coalesce(p_body,''),youtube_id=nullif(trim(p_youtube_id),'') where id=1;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_site_home','1','{}'::jsonb);
end$$;
-- Compute points at each day's end from weekly cumulative quantities. Only
-- daily point increments are returned (no raw activities or dates of individual sessions).
-- All current members are included, even if they have no activities.
create function public.my_team_timeline(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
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
  select user_id,activity_date,sum(delta) delta from increments group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
revoke execute on function public.get_site_home(),public.admin_save_site_home(text,text,text),public.my_team_timeline(uuid) from public,anon,authenticated;
grant execute on function public.get_site_home() to anon,authenticated;
grant execute on function public.admin_save_site_home(text,text,text),public.my_team_timeline(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
