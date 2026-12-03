-- 060: align weekly charts with official scores, keep hidden rewards private,
-- and reuse collective progress when constructing cards.
begin;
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
    select m.team_id, c.team_scoring, c.max_team_size,c.starts_on,c.ends_on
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
  ), activity_rows as materialized (
    select a.user_id,a.rule_id,a.activity_date,a.quantity from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from activity_rows a group by 1,2,3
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
  ), bonus_rows as materialized (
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
  , collective_awards as materialized (select a.* from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a), week_totals as (
    select x.wk,sum(x.sport)/d.n sport_points,sum(x.bonus)/d.n+sum(x.collective) bonus_points
    from (
      select wk,points sport,0::numeric bonus,0::numeric collective from all_breakdown
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points,0::numeric from bonus_rows
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,0::numeric,points from collective_awards
    ) x cross join (select case when o.team_scoring='average' then greatest(1,(select count(*) from roster)) else 1 end::numeric n from own o) d
    group by x.wk,d.n
  ), team_honors as materialized (
    select h.* from own o cross join lateral public.success_awards_from_bonuses(p_challenge,auth.uid(),true,
      (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b)) h
    where h.scope='team'
  )
  select jsonb_build_object(
    'team_id', o.team_id,
    'collective_bonus_points',(select coalesce(sum(a.points),0) from collective_awards a),
    'collective_weekly_points',(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'collective_bonuses',public.collective_bonus_cards(p_challenge,o.team_id,p_week),
    'activity_count',(select count(*) from activity_rows),
    'active_days',(select count(distinct activity_date) from activity_rows),
    'sports_count',(select count(distinct rule_id) from activity_rows),
    'weekly_totals',(select coalesce(jsonb_agg(jsonb_build_object('week',w.wk,'sport_points',coalesce(t.sport_points,0),'bonus_points',coalesce(t.bonus_points,0)) order by w.wk),'[]'::jsonb)
       from (select generate_series(date_trunc('week',o.starts_on::timestamp),date_trunc('week',o.ends_on::timestamp),interval '7 days')::date wk) w
       left join week_totals t on t.wk=w.wk),
    'honors',(select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.id),'[]'::jsonb) from team_honors h),
    'success_catalog',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled and s.scope='team'),
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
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
create or replace function public.team_profile(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
  with own as materialized (
    select t.id team_id,t.name,t.emblem,c.team_scoring,c.max_team_size,c.starts_on,c.ends_on
    from public.teams t join public.challenges c on c.id=t.challenge_id
    where t.id=p_team and t.challenge_id=p_challenge and public.app_active()
      and (c.status<>'draft' or public.is_admin())
      and (public.is_admin() or exists(select 1 from public.memberships v where v.challenge_id=p_challenge and v.user_id=auth.uid()))
  ), roster as materialized (
    select m.user_id,coalesce(m.display_name,p.display_name) display_name from own o join public.memberships m on m.team_id=o.team_id and m.challenge_id=p_challenge
    join public.profiles p on p.id=m.user_id
  ), activity_rows as materialized (
    select a.user_id,a.rule_id,a.activity_date,a.quantity from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from activity_rows a group by 1,2,3
  ), all_breakdown as materialized (
    select q.user_id, q.rule_id, q.wk, r.label, r.unit, q.quantity,
      public.compute_rule_points(
        q.quantity, r.units_per_point, r.full_rate_limit, r.excess_rate,
        r.second_rate_limit, r.final_rate, r.weekly_points_cap, r.rounding
      ) points
    from quantities q
    join public.rules r on r.id = q.rule_id
  ), bonus_rows as materialized (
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

  )
  , collective_awards as materialized (select a.* from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a), week_totals as (
    select x.wk,sum(x.sport)/d.n sport_points,sum(x.bonus)/d.n+sum(x.collective) bonus_points
    from (
      select wk,points sport,0::numeric bonus,0::numeric collective from all_breakdown
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points,0::numeric from bonus_rows
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,0::numeric,points from collective_awards
    ) x cross join (select case when o.team_scoring='average' then greatest(1,(select count(*) from roster)) else 1 end::numeric n from own o) d
    group by x.wk,d.n
  ), team_honors as materialized (
    select h.* from own o cross join lateral public.success_awards_from_bonuses(p_challenge,(select r.user_id from roster r order by r.user_id limit 1),true,
      (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b)) h
    where h.scope='team'
  )

  select jsonb_build_object(
    'team_id', o.team_id,'name',o.name,'emblem',o.emblem,
    'collective_bonus_points',(select coalesce(sum(a.points),0) from collective_awards a),
    'collective_weekly_points',(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'visible_collective_awards',(select coalesce(jsonb_agg(jsonb_build_object('id',a.bonus_id::text||':'||a.bucket::text,'title',b.title,'points',a.points,'activity_date',a.activity_date) order by a.activity_date desc,b.title,a.bonus_id),'[]'::jsonb) from collective_awards a join public.collective_bonuses b on b.id=a.bonus_id where b.visible),
    'activity_count',(select count(*) from activity_rows),
    'active_days',(select count(distinct activity_date) from activity_rows),
    'sports_count',(select count(distinct rule_id) from activity_rows),
    'weekly_totals',(select coalesce(jsonb_agg(jsonb_build_object('week',w.wk,'sport_points',coalesce(t.sport_points,0),'bonus_points',coalesce(t.bonus_points,0)) order by w.wk),'[]'::jsonb)
       from (select generate_series(date_trunc('week',o.starts_on::timestamp),date_trunc('week',o.ends_on::timestamp),interval '7 days')::date wk) w
       left join week_totals t on t.wk=w.wk),
    'honors',(select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.id),'[]'::jsonb) from team_honors h),
    'success_catalog',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled and s.scope='team'),
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),

    'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'weekly_points',m.weekly_points) order by m.points desc,m.display_name,m.user_id),'[]'::jsonb) from members m)
  )
  from own o
$$;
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
 ), auto_days as materialized (
  select b.*,r.criterion from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b
  join public.automatic_bonuses r on r.id=b.bonus_id
 ), bonus_rows as materialized (
  select b.id::text id,b.user_id,b.activity_date,e.title label,b.points,'qr'::text kind,b.claimed_at occurred_at,false collective
  from members m join public.bonus_claims b on b.challenge_id=p_challenge and b.user_id=m.user_id join public.bonus_events e on e.id=b.event_id
  union all
  select 'group-'||b.activity_date::text,b.user_id,b.activity_date,'Bonus de groupe',b.points,'group',null::timestamptz,false
  from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b
  union all
  select b.bonus_id::text||'-'||b.activity_date::text,b.user_id,b.activity_date,b.title,b.points,'automatic',null::timestamptz,b.criterion='team_points'
  from auto_days b
 ), honors as materialized (
  select * from public.success_awards_from_bonuses(p_challenge,p_user,true,
    (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b))
 ), entries as (
  select 'activity:'||a.id::text id,'activity'::text kind,m.user_id,null::uuid team_id,m.name actor,r.label,
   a.activity_date,a.submitted_at occurred_at,a.quantity,r.unit,null::numeric points,null::text icon
  from members m cross join lateral (
   select a.id,a.rule_id,a.activity_date,a.submitted_at,a.quantity from public.activities a
   where a.challenge_id=p_challenge and a.user_id=m.user_id
   order by coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto') desc,a.id limit 6
  ) a join public.rules r on r.id=a.rule_id
  union all
  select case b.kind when 'qr' then 'qr:'||b.id when 'group' then 'group:'||m.user_id::text||':'||b.activity_date::text else 'auto:'||m.user_id::text||':'||replace(b.id,'-'||b.activity_date::text,':'||b.activity_date::text) end,
    'bonus',m.user_id,null::uuid,m.name,b.label,b.activity_date,b.occurred_at,null::numeric,null::text,b.points,case when b.kind='group' then 'team' else 'bolt' end
  from bonus_rows b join members m on m.user_id=b.user_id where not b.collective
  union all
  select distinct 'team-bonus:'||o.team_id::text||':'||replace(b.id,'-'||b.activity_date::text,':'||b.activity_date::text),'team_bonus',null::uuid,o.team_id,o.team_name,b.label,b.activity_date,null::timestamptz,null::numeric,null::text,b.points,'team'
  from bonus_rows b cross join own o where b.collective and o.team_id is not null
  union all
  select 'collective-bonus:'||o.team_id::text||':'||a.bonus_id::text||':'||a.bucket::text,'collective_bonus',null::uuid,o.team_id,o.team_name,c.title,a.activity_date,null::timestamptz,null::numeric,null::text,a.points,'team'
  from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a join public.collective_bonuses c on c.id=a.bonus_id
  where o.team_id is not null and a.team_id=o.team_id and c.visible
  union all
  select 'honor:'||m.user_id::text||':'||h.id,'honor',m.user_id,null::uuid,m.name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h join members m on m.user_id=h.user_id where h.scope='personal'
  union all
  select 'team-honor:'||o.team_id::text||':'||h.id,'team_honor',null::uuid,o.team_id,o.team_name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h cross join own o where h.scope='team' and o.team_id is not null
 ), candidates as materialized (
  -- Date-only entries retain their known day and no fictional timestamp.
  select e.*,coalesce(e.occurred_at,e.activity_date::timestamp at time zone 'America/Toronto') sort_at,
   case e.kind when 'team_honor' then 0 when 'collective_bonus' then 1 when 'team_bonus' then 2 when 'honor' then 3 else 4 end sort_kind
  from entries e
 ), latest_activities as (
  select e.* from candidates e where e.kind='activity'
  order by e.sort_at desc,e.sort_kind,e.id limit 6
 ), latest_rewards as (
  select e.* from candidates e where e.kind in ('honor','team_honor','team_bonus','collective_bonus')
  order by e.sort_at desc,e.sort_kind,e.id limit 2
 ), ordered as (
  select * from latest_activities union all select * from latest_rewards
 )
 select jsonb_build_object(
  'bonus_total',(select coalesce(sum(b.points),0) from bonus_rows b where b.user_id=p_user),
  'recent_successes',coalesce((select jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id) from
    (select id,activity_date,label,points,kind from bonus_rows where user_id=p_user order by activity_date desc,kind,id limit 3) b),'[]'::jsonb),
  'entries',coalesce((select jsonb_agg(to_jsonb(e)-'sort_at'-'sort_kind' order by e.sort_at desc,e.sort_kind,e.id) from ordered e),'[]'::jsonb),
  'honors',coalesce((select jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.label,h.id) from
   (select * from honors where user_id=p_user or scope='team' order by activity_date desc,label,id limit 3) h),'[]'::jsonb)
 )
$$;
create or replace function public.collective_bonus_cards(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with wk as (select date_trunc('week',p_week::timestamp)::date d),
 roster as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge and m.team_id=p_team
 ), config as materialized (
  select b.*,r.label sport,r.unit from public.collective_bonuses b left join public.rules r on r.id=b.rule_id where b.challenge_id=p_challenge and b.enabled and b.visible
 ), progress as materialized (
  select e.* from public.collective_bonus_evaluation(p_challenge,p_team) e join config c on c.id=e.bonus_id
 ), size as materialized (select count(*)::int n from roster),
 qualified as (
  select e.bonus_id,e.bucket,e.reached_on,
   public.collective_required_members(c.participation_mode,c.minimum_members,s.n) required,
   row_number() over(partition by e.bonus_id,e.bucket order by e.reached_on,e.user_id) rn
  from progress e join config c on c.id=e.bonus_id cross join size s
  where e.reached_on is not null and s.n>=2 and e.team_id=p_team
 ), achieved as (
  select q.bonus_id,q.bucket,q.reached_on activity_date from qualified q where q.rn=q.required
  union all
  select c.id,c.starts_on,d.activity_date from config c cross join size s
  cross join lateral public.team_size_crossing(p_challenge,p_team,c.threshold::int,c.starts_on,c.ends_on,c.weekdays) d
  where c.criterion='team_size' and s.n>=c.threshold
 ), ranked as (
  select a.*,row_number() over(partition by a.bonus_id order by a.activity_date,a.bucket) rn from achieved a
 ), awards as materialized (
  select a.bonus_id,a.bucket,a.activity_date from ranked a join config c on c.id=a.bonus_id
  where c.frequency<>'once' or a.rn=1
 ), slots as (
  select c.id,case when c.criterion='weekly_days' then coalesce(a.bucket,w.d) else c.starts_on end bucket
  from config c cross join wk w left join awards a on a.bonus_id=c.id
  where c.frequency='once' and ((c.starts_on<=w.d+6 and c.ends_on>=w.d) or a.bonus_id is not null)
  union all select c.id,w.d from config c cross join wk w where c.frequency='weekly' and c.starts_on<=w.d+6 and c.ends_on>=w.d
  union all select c.id,d.day::date from config c cross join wk w cross join lateral generate_series(greatest(w.d,c.starts_on)::timestamp,least(w.d+6,c.ends_on)::timestamp,interval '1 day') d(day)
   where c.frequency='daily' and extract(isodow from d.day)::smallint=any(c.weekdays)
 )
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',c.id,'bucket',s.bucket,'title',c.title,'description',c.description,'criterion',c.criterion,'threshold',c.threshold,'points',c.points,'frequency',c.frequency,
  'participation_mode',c.participation_mode,'minimum_members',c.minimum_members,
  'required_members',case when c.criterion='team_size' then c.threshold::int else public.collective_required_members(c.participation_mode,c.minimum_members,(select count(*)::int from roster)) end,
  'team_size',(select count(*)::int from roster),
  'starts_on',c.starts_on,'ends_on',c.ends_on,'weekdays',c.weekdays,'sport',c.sport,'unit',c.unit,'earned_on',a.activity_date,
  'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.name,'progress',coalesce(e.progress,0),'complete',e.reached_on is not null) order by m.name,m.user_id),'[]'::jsonb)
   from roster m left join progress e on e.bonus_id=c.id and e.bucket=s.bucket and e.user_id=m.user_id)
 ) order by (a.activity_date is not null),c.title,s.bucket,c.id),'[]'::jsonb)
 from slots s join config c on c.id=s.id left join awards a on a.bonus_id=s.id and a.bucket=s.bucket
$$;
revoke execute on function public.scoped_activity_feed(uuid,uuid),public.collective_bonus_cards(uuid,uuid,date) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
