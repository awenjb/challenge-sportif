-- 031: optional team bonus progress, scoped to the viewer's own team.
begin;
alter table public.automatic_bonuses add column show_team_progress boolean not null default false,
 add constraint automatic_bonus_team_progress_check check(not show_team_progress or criterion='team_points');

create function public.admin_set_team_bonus_progress(p_challenge uuid,p_bonus uuid,p_visible boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_visible is null then raise exception 'Valeur manquante';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for no key update;
 if not found then raise exception 'Édition non modifiable';end if;
 update public.automatic_bonuses set show_team_progress=p_visible
 where challenge_id=p_challenge and id=p_bonus and criterion='team_points';
 if not found then raise exception 'Bonus collectif introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail)
 values(auth.uid(),'set_team_bonus_progress',p_bonus::text,jsonb_build_object('challenge_id',p_challenge,'visible',p_visible));
end$$;

-- Keep the existing 8-argument RPC and add an atomic creation variant.
create function public.admin_create_progress_bonus(p_challenge uuid,p_title text,p_criterion text,p_threshold numeric,p_points numeric,p_start date,p_end date,p_frequency text,p_show_team_progress boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare new_id uuid;
begin
 new_id:=public.admin_create_progress_bonus(p_challenge,p_title,p_criterion,p_threshold,p_points,p_start,p_end,p_frequency);
 if p_show_team_progress is null then raise exception 'Valeur manquante';end if;
 if p_show_team_progress then
   perform public.admin_set_team_bonus_progress(p_challenge,new_id,true);
 end if;
 return new_id;
end$$;

revoke execute on function public.admin_set_team_bonus_progress(uuid,uuid,boolean),
 public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text,boolean) from public,anon,authenticated;
grant execute on function public.admin_set_team_bonus_progress(uuid,uuid,boolean),
 public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text,boolean) to authenticated;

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


notify pgrst,'reload schema';
commit;
