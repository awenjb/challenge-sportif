-- 046: persistent manual order for the success collection.
begin;
alter table public.event_successes add column if not exists sort_order bigint;
-- Preserve the existing alphabetical order when upgrading; never reset an
-- already configured order on replay.
with ordered as (
 select id,row_number() over(partition by challenge_id order by title,id) pos
 from public.event_successes
 where sort_order is null
)
update public.event_successes s set sort_order=o.pos from ordered o where o.id=s.id;
alter table public.event_successes alter column sort_order set not null;
create unique index if not exists event_successes_display_order_idx on public.event_successes(challenge_id,sort_order);
-- Append creations, including calls using the original admin_save_success API.
create or replace function public.append_success_order() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-success-order:'||new.challenge_id::text,0));
 select coalesce(max(s.sort_order),0)+1 into new.sort_order from public.event_successes s where s.challenge_id=new.challenge_id;
 return new;
end$$;
revoke execute on function public.append_success_order() from public,anon,authenticated;
drop trigger if exists append_success_order on public.event_successes;
create trigger append_success_order before insert on public.event_successes for each row execute function public.append_success_order();

create or replace function public.admin_move_success(p_challenge uuid,p_id uuid,p_direction integer)
returns void language plpgsql security definer set search_path='' as $$
declare pos bigint; neighbor_id uuid; neighbor_pos bigint; temporary_pos bigint;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_direction is null or p_direction not in (-1,1) then raise exception 'Direction invalide';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-success-order:'||p_challenge::text,0));
 select s.sort_order into pos from public.event_successes s where s.challenge_id=p_challenge and s.id=p_id for update;
 if not found then raise exception 'Succès introuvable';end if;
 if p_direction=-1 then
  select s.id,s.sort_order into neighbor_id,neighbor_pos from public.event_successes s where s.challenge_id=p_challenge and s.sort_order<pos order by s.sort_order desc limit 1 for update;
 else
  select s.id,s.sort_order into neighbor_id,neighbor_pos from public.event_successes s where s.challenge_id=p_challenge and s.sort_order>pos order by s.sort_order limit 1 for update;
 end if;
 if not found then return;end if;
 -- Use an unused position during the swap to satisfy the unique index.
 select max(s.sort_order)+1 into temporary_pos from public.event_successes s where s.challenge_id=p_challenge;
 update public.event_successes set sort_order=temporary_pos where challenge_id=p_challenge and id=p_id;
 update public.event_successes set sort_order=pos where challenge_id=p_challenge and id=neighbor_id;
 update public.event_successes set sort_order=neighbor_pos where challenge_id=p_challenge and id=p_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'move_success',p_id::text,jsonb_build_object('challenge_id',p_challenge,'direction',p_direction));
end$$;
revoke execute on function public.admin_move_success(uuid,uuid,integer) from public,anon,authenticated;
grant execute on function public.admin_move_success(uuid,uuid,integer) to authenticated;
create or replace function public.admin_successes(p_challenge uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(s) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge);
end$$;
create or replace function public.admin_delete_success(p_challenge uuid,p_id uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-success-order:'||p_challenge::text,0));
 delete from public.event_successes where id=p_id and challenge_id=p_challenge;
 if not found then raise exception 'Succès introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'delete_success',p_id::text,jsonb_build_object('challenge_id',p_challenge));
end$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,coalesce(target.display_name,p.display_name) display_name,target.display_name is not null as custom_name,t.name team_name,
 (target.user_id=auth.uid() or public.is_admin() or coalesce(viewer.team_id=target.team_id,false)) as can_view_statistics,c.starts_on,c.ends_on as planned_end,c.group_bonus_points,c.group_bonus_weekly_limit,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as elapsed_end
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 left join public.memberships viewer on viewer.challenge_id=target.challenge_id and viewer.user_id=auth.uid()
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin()) and (viewer.user_id is not null or public.is_admin())
 ), group_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_group_bonus_days(p_challenge,x.user_id,null) a
 ), auto_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_automatic_bonus_days(p_challenge,x.user_id,null) a
 ), group_awards as (
 select a.id,'group-'||b.activity_date::text as bonus_key,'Bonus de groupe'::text as title,b.points
 from group_days b join public.challenges c on c.id=p_challenge
 cross join lateral (
 select x.id from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and cardinality(x.group_member_ids)>=c.group_bonus_min_members order by x.id limit 1
 ) a where b.user_id=p_user
 ), auto_awards as (
 select a.id,b.bonus_id::text||'-'||b.activity_date::text,b.title,b.points
 from auto_days b join public.automatic_bonuses r on r.id=b.bonus_id
 cross join lateral (
 select q.id from (
 select x.id,sum(x.quantity) over(order by x.id rows unbounded preceding) as cumulative_q
 from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and (r.rule_id is null or x.rule_id=r.rule_id)
 ) q where q.cumulative_q>=r.min_quantity order by q.id limit 1
 ) a where b.user_id=p_user and r.criterion<>'team_points'
 ), awards(activity_id,bonus_key,title,points) as materialized (
 select * from group_awards union all select * from auto_awards
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,a.group_member_ids,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), award_tags as (
 select a.activity_id,jsonb_agg(jsonb_build_object('title',a.title,'points',a.points) order by a.title,a.bonus_key) tags from awards a group by a.activity_id
 ), sport_rows as (
 select a.id,a.rule_id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 ,coalesce(t.tags,'[]'::jsonb) as earned_bonuses
 from running a join public.rules r on r.id=a.rule_id left join award_tags t on t.activity_id=a.id
 ), best_friend as (
 select p.id,coalesce(pm.display_name,p.display_name) display_name,count(distinct a.id) as activities
 from running a cross join allowed x cross join lateral unnest(a.group_member_ids) as peer(user_id)
 join public.profiles p on p.id=peer.user_id
 left join public.memberships pm on pm.challenge_id=p_challenge and pm.user_id=p.id
 where peer.user_id<>p_user and x.can_view_statistics
 group by p.id,coalesce(pm.display_name,p.display_name)
 order by count(distinct a.id) desc,coalesce(pm.display_name,p.display_name),p.id limit 1
 ), favorite as (
 select a.rule_id,a.label,sum(a.points) points from sport_rows a group by a.rule_id,a.label
 having sum(a.points)>0 order by sum(a.points) desc,a.label,a.rule_id limit 1
 ), bonus_rows as (
 select b.id::text as id,b.activity_date,e.title as label,b.points,'qr'::text as kind
 from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join allowed x on x.user_id=b.user_id where b.challenge_id=p_challenge
 union all
 select 'group-'||b.activity_date::text,b.activity_date,'Bonus de groupe',b.points,'group'
 from group_days b
 union all select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic' from auto_days b
 ), sport_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from sport_rows
 ), bonus_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from bonus_rows
 ), stats_days as (
 select activity_date,sum(sport_points) sport_points,sum(bonus_points) bonus_points,sum(activities) activities
 from (
   select activity_date,points sport_points,0::numeric bonus_points,1::integer activities from sport_rows
   union all select activity_date,0::numeric,points,0 from bonus_rows
 ) d where coalesce(p_offset,0)<=0 group by activity_date
 ), stats_sports as (
 select rule_id,label,unit,sum(quantity) quantity,sum(points) points,count(*) activities
 from sport_rows where coalesce(p_offset,0)<=0 group by rule_id,label,unit
 ), rows as (
 select * from sport_rows order by activity_date desc,id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'custom_name',case when x.user_id=auth.uid() then x.custom_name else null end,'team',x.team_name,'points',st.total+bt.total,'weekly_points',st.weekly+bt.weekly,
 'total',(select count(*) from sport_rows),
 -- Fingerprint the complete scored history, not just the current page.
 'history_version',(select md5(coalesce(string_agg(md5((case when x.can_view_statistics then to_jsonb(a) else to_jsonb(a)-'earned_bonuses' end)::text),'' order by a.activity_date desc,a.id),'')) from sport_rows a),
 'can_view_statistics',x.can_view_statistics,
 'statistics',case when x.can_view_statistics and coalesce(p_offset,0)<=0 then jsonb_build_object(
   'starts_on',x.starts_on,'ends_on',x.elapsed_end,
   'streak_bonuses',(select coalesce(jsonb_agg(jsonb_build_object(
     'id',b.id,'title',b.title,'threshold',b.threshold,'points',b.points,'frequency',b.frequency,
     'starts_on',b.starts_on,'ends_on',b.ends_on,
     'earned_count',(select count(*) from bonus_rows a where a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text)
   ) order by b.starts_on,b.title,b.id),'[]'::jsonb) from public.automatic_bonuses b
   where b.challenge_id=p_challenge and b.criterion='streak' and b.enabled and b.show_profile_progress),
   'bonus_max',greatest(bt.total,
     -- At most the configured number of distinct eligible days per Monday-based week.
     coalesce((select sum(least(x.group_bonus_weekly_limit,
       least(x.planned_end,w.monday+6)-greatest(x.starts_on,w.monday)+1)*x.group_bonus_points)
       from (select date_trunc('week',x.starts_on::timestamp)::date+7*n as monday
         from generate_series(0,(date_trunc('week',x.planned_end::timestamp)::date-date_trunc('week',x.starts_on::timestamp)::date)/7) n) w),0)
     -- One QR claim per event; keep points already earned even if the event is disabled.
     +coalesce((select sum(coalesce(b.points,e.points)) from public.bonus_events e
       left join public.bonus_claims b on b.event_id=e.id and b.user_id=x.user_id
       where e.challenge_id=p_challenge and (b.id is not null or (e.enabled and e.starts_on<=x.planned_end and e.ends_on>=x.starts_on))),0)
     -- Upper bound for each recurrence, limited to the scheduled edition.
     +coalesce((select sum(a.points*case when a.frequency='once' then least(d.n,1) else d.n end)
       from public.automatic_bonuses a cross join lateral (
         select case
           when a.criterion='weekly_days' then (select count(*) from (select date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp) wk from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g group by 1 having count(*)>=a.threshold) w)
           when a.criterion='team_points' then (select count(distinct date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp)) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g)
           when a.criterion='streak' then floor(greatest(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)+1)/a.threshold)
           else (select count(*) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g where extract(isodow from greatest(a.starts_on,x.starts_on)+g)::smallint=any(a.weekdays))
         end n
       ) d where a.challenge_id=p_challenge and a.enabled),0)),
   'days',(select coalesce(jsonb_agg(to_jsonb(d) order by d.activity_date),'[]'::jsonb) from stats_days d),
   'sports',(select coalesce(jsonb_agg(to_jsonb(a) order by a.points desc,a.label,a.rule_id),'[]'::jsonb) from stats_sports a)
 ) else null end,
 'quota_count',case when x.can_view_statistics then coalesce((select q.n from public.quota_counts(p_challenge,x.user_id) q where q.user_id=x.user_id),0) else null end,
 'sport_total',st.total,
 'favorite_activity',case when x.can_view_statistics then (select jsonb_build_object('label',f.label,'points',f.points) from favorite f) else null end,
 'best_friend',(select jsonb_build_object('name',f.display_name,'activities',f.activities) from best_friend f),
 'rows',(select coalesce(jsonb_agg(case when x.can_view_statistics then to_jsonb(r) else to_jsonb(r)-'earned_bonuses' end order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b) else '[]'::jsonb end,
 'success_catalog',case when x.can_view_statistics then (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled) else '[]'::jsonb end,
 'honors',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.label,h.id),'[]'::jsonb) from public.scoped_successes(p_challenge,p_user) h) else '[]'::jsonb end,
 'bonus_total',case when x.can_view_statistics then bt.total else null end)
 from allowed x cross join sport_totals st cross join bonus_totals bt
$$;
notify pgrst,'reload schema';
commit;
