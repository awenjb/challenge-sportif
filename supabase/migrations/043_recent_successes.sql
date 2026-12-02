-- 043: recent personal successes, using official scoped bonus calculations.
-- Only the authenticated member's earned bonuses are returned; no extra public RPC.
begin;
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
notify pgrst,'reload schema';
commit;
