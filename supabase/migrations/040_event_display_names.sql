-- 040: per-edition display names, falling back to the account name.
begin;
alter table public.memberships add column display_name text
 check(display_name is null or (length(display_name) between 1 and 60 and btrim(display_name)=display_name and display_name !~ '[[:cntrl:]]'));
create function public.rename_my_event_profile(p_challenge uuid,p_name text) returns text language plpgsql security definer set search_path='' as $$
declare n text; result text;
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 if p_name is not null then
   n:=btrim(regexp_replace(btrim(p_name),'[[:space:]]+',' ','g'));
   if length(n) not between 1 and 60 or n~'[[:cntrl:]]' then raise exception 'Le nom doit contenir entre 1 et 60 caractères';end if;
 end if;
 update public.memberships m set display_name=n where m.user_id=auth.uid() and m.challenge_id=p_challenge and exists(select 1 from public.challenges c where c.id=m.challenge_id and (c.status<>'draft' or public.can_manage_event(c.id)));
 if not found then raise exception 'Inscription introuvable';end if;
 select coalesce(n,p.display_name) into result from public.profiles p where p.id=auth.uid();
 return result;
end$$;
revoke execute on function public.rename_my_event_profile(uuid,text) from public,anon,authenticated;
grant execute on function public.rename_my_event_profile(uuid,text) to authenticated;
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
 'bonus_total',case when x.can_view_statistics then bt.total else null end)
 from allowed x cross join sport_totals st cross join bonus_totals bt
$$;
create or replace function public.my_edition_context(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('member',jsonb_build_object('team_id',m.team_id,'display_name',coalesce(m.display_name,p.display_name)),
 'team',case when t.id is null then null else jsonb_build_object('id',t.id,'name',t.name,'invite_code',t.invite_code,'members',(select count(*) from public.memberships m2 where m2.team_id=t.id)) end)
 from public.memberships m join public.challenges c on c.id=m.challenge_id join public.profiles p on p.id=m.user_id
 left join public.teams t on t.id=m.team_id and t.challenge_id=m.challenge_id
 where m.challenge_id=p_challenge and m.user_id=auth.uid() and public.app_active() and (c.status<>'draft' or public.can_manage_event(c.id))
$$;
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
    ), teams as (
      select t.id, t.name,
        case when mode = 'average' then avg(m.points) else sum(m.points) end points,
        case when mode = 'average' then avg(m.weekly_points) else sum(m.weekly_points) end weekly_points,
        sum(m.activity_count)::bigint activity_count,
        sum(m.weekly_activity_count)::bigint weekly_activity_count,
        sum(m.quota_count)::bigint quota_count
      from members m join public.teams t on t.id = m.team_id and t.challenge_id = p_challenge
      group by t.id, t.name
    )
    select jsonb_build_object(
      'individual', (select coalesce(jsonb_agg(to_jsonb(i) order by i.points desc, i.name, i.id), '[]'::jsonb) from individuals i),
      'teams', (select coalesce(jsonb_agg(to_jsonb(t) order by t.points desc, t.name, t.id), '[]'::jsonb) from teams t)
    )
  );
end;
$$;
create or replace function public.my_team_peers(p_challenge uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(m.display_name,p.display_name))
    order by coalesce(m.display_name,p.display_name), p.id), '[]'::jsonb)
  from public.memberships own
  join public.challenges c on c.id = own.challenge_id
  join public.memberships m on m.challenge_id = own.challenge_id and m.team_id = own.team_id
  join public.profiles p on p.id = m.user_id
  where own.challenge_id = p_challenge and own.user_id = auth.uid()
    and m.user_id <> auth.uid() and not p.suspended and public.app_active()
    and (c.status <> 'draft' or public.is_admin());
$$;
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
    select m.team_id, c.team_scoring, c.max_team_size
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
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
    group by 1,2,3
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
  ), bonus_rows as (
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
  select jsonb_build_object(
    'team_id', o.team_id,
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0),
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
create or replace function public.my_team_timeline(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.starts_on,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as last_day
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select m.user_id,coalesce(m.display_name,p.display_name) display_name from public.memberships m join own o on o.team_id=m.team_id join public.profiles p on p.id=m.user_id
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
  select user_id,activity_date,sum(delta) delta from (select * from increments union all select b.user_id,b.activity_date,b.points from own o cross join lateral public.scoped_group_bonus_days(p_challenge,null,o.team_id) b where b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from public.bonus_claims b join members m on m.user_id=b.user_id cross join own o where b.challenge_id=p_challenge and b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,o.team_id) b where b.activity_date between o.starts_on and o.last_day) d group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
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
 ), team_ranks as (
   select t.name,case when c.team_scoring='average' then avg(m.points) else sum(m.points) end points,
   case when c.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end weekly_points
   from members m join public.teams t on t.id=m.team_id and t.challenge_id=c.id group by t.id,t.name
 )
 select jsonb_build_object(
 'teams',coalesce((select jsonb_agg(to_jsonb(t) order by t.name,t.id) from public.teams t where t.challenge_id=c.id),'[]'::jsonb),
 'members',coalesce((select jsonb_agg(to_jsonb(m) order by m.display_name,m.user_id) from members m),'[]'::jsonb),
 'activity_count',(select count(*) from public.activities a where a.challenge_id=c.id),
 'individual',coalesce((select jsonb_agg(jsonb_build_object('name',m.display_name,'points',m.points,'weekly_points',m.weekly_points) order by m.points desc,m.display_name,m.user_id) from members m),'[]'::jsonb),
 'team_ranks',coalesce((select jsonb_agg(to_jsonb(t) order by t.points desc,t.name) from team_ranks t),'[]'::jsonb))
 );
end$$;
create or replace function public.admin_activities_export_page(p_challenge uuid,p_offset integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q) order by q.activity_date desc,q.id),'[]'::jsonb))
 from (select a.id,a.user_id,coalesce(m.display_name,p.display_name) display_name,a.rule_id,r.label,r.unit,a.activity_date,a.quantity
 from public.activities a join public.profiles p on p.id=a.user_id join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id join public.rules r on r.id=a.rule_id
 where a.challenge_id=p_challenge order by a.activity_date desc,a.id limit 500 offset greatest(coalesce(p_offset,0),0)) q);
end$$;
create or replace function public.admin_activities(p_challenge uuid,p_offset integer default 0,p_user uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb),'total',(select count(*) from public.activities a where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user))) from (select a.*,coalesce(m.display_name,p.display_name) display_name,r.label,r.unit from public.activities a join public.profiles p on p.id=a.user_id join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id join public.rules r on r.id=a.rule_id where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user) order by a.activity_date desc,a.id limit 50 offset greatest(coalesce(p_offset,0),0)) q);
end$$;
create or replace function public.leaderboard(p_challenge uuid,p_week date,p_teams boolean) returns table(name text,points numeric,weekly_points numeric) language sql stable security definer set search_path='' as $$
 with totals as(select * from public.score_members(p_challenge,p_week)),
 ranked as(
 select coalesce(m.display_name,p.display_name) n,t.points pts,t.weekly_points wp from totals t join public.profiles p on p.id=t.user_id join public.memberships m on m.challenge_id=p_challenge and m.user_id=t.user_id where not p_teams
 union all
 select tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end
 from totals t join public.teams tm on tm.id=t.team_id join public.challenges c on c.id=tm.challenge_id where p_teams group by tm.id,tm.name,c.team_scoring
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
 ), ranked as (
 select t.user_id rid,coalesce(m.display_name,p.display_name) n,t.points pts,t.weekly_points wp,coalesce(a.n,0) ac,coalesce(a.wn,0) wac from totals t join public.profiles p on p.id=t.user_id join public.memberships m on m.challenge_id=p_challenge and m.user_id=t.user_id left join counts a on a.user_id=t.user_id where not p_teams
 union all
 select tm.id,tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end,coalesce(sum(a.n),0)::bigint,coalesce(sum(a.wn),0)::bigint
 from totals t join public.teams tm on tm.id=t.team_id join allowed c on c.id=tm.challenge_id left join counts a on a.user_id=t.user_id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select rid,n,pts,wp,ac,wac from ranked order by pts desc,n,rid
$$;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',2,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
-- Only team/identity changes invalidate numeric scores. Names are resolved live.
create function public.ranking_membership_changed() returns trigger language plpgsql security definer set search_path='' as $$
declare edition_id uuid;
begin
 for edition_id in
 select distinct challenge_id from (
  (select challenge_id,user_id,team_id from old_rows except select challenge_id,user_id,team_id from new_rows)
  union
  (select challenge_id,user_id,team_id from new_rows except select challenge_id,user_id,team_id from old_rows)
 ) changed order by challenge_id
 loop perform public.invalidate_ranking_cache(edition_id);end loop;
 return null;
end$$;
revoke execute on function public.ranking_membership_changed() from public,anon,authenticated;
drop trigger ranking_updated on public.memberships;
create trigger ranking_updated after update on public.memberships referencing old table as old_rows new table as new_rows for each statement execute function public.ranking_membership_changed();
notify pgrst,'reload schema';
commit;
