-- 020: named weekly bonuses of current teammates.
-- Access is restricted to the requester's own team. Never return QR tokens.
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
    select m.team_id, c.team_scoring, c.max_team_size
    from public.memberships m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = auth.uid()
      and m.challenge_id = p_challenge
      and m.team_id is not null
      and public.app_active()
      and (c.status <> 'draft' or public.is_admin())
  ), members as (
    select s.user_id, p.display_name, s.points, s.weekly_points
    from public.score_members(p_challenge, p_week) s
    join own o on o.team_id = s.team_id
    join public.profiles p on p.id = s.user_id
  ), quantities as (
    select a.user_id, a.rule_id, sum(a.quantity) quantity
    from public.activities a
    join members m on m.user_id = a.user_id
    where a.challenge_id = p_challenge
      and date_trunc('week', a.activity_date::timestamp)::date
        = date_trunc('week', p_week::timestamp)::date
    group by a.user_id, a.rule_id
  ), breakdown as (
    select q.user_id, q.rule_id, r.label, r.unit, q.quantity,
      public.compute_rule_points(
        q.quantity, r.units_per_point, r.full_rate_limit, r.excess_rate,
        r.second_rate_limit, r.final_rate, r.weekly_points_cap, r.rounding
      ) points
    from quantities q
    join public.rules r on r.id = q.rule_id
  -- Keep only genuinely earned bonuses, with the same sources as scoring.
  ), bonus_rows as (
    select b.user_id, b.id::text id, b.activity_date,
      e.title label, b.points, 'qr'::text kind
    from public.bonus_claims b
    join public.bonus_events e on e.id = b.event_id
    join members m on m.user_id = b.user_id
    where b.challenge_id = p_challenge

    union all

    select b.user_id, 'group-' || b.activity_date::text, b.activity_date,
      'Bonus de groupe', b.points, 'group'
    from public.group_bonus_days(p_challenge) b
    join members m on m.user_id = b.user_id

    union all

    select b.user_id, b.bonus_id::text || '-' || b.activity_date::text,
      b.activity_date, b.title, b.points, 'automatic'
    from public.automatic_bonus_days(p_challenge) b
    join members m on m.user_id = b.user_id
  ), weekly_bonuses as (
    select *
    from bonus_rows
    where date_trunc('week', activity_date::timestamp)::date
      = date_trunc('week', p_week::timestamp)::date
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

notify pgrst, 'reload schema';
commit;
