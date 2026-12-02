-- 022: editorial promotion of bonuses, independent of scoring.
begin;

alter table public.bonus_events add column featured boolean not null default false;
alter table public.automatic_bonuses add column featured boolean not null default false;
alter table public.challenges add column group_bonus_featured boolean not null default false;

create function public.admin_set_bonus_featured(
  p_challenge uuid, p_kind text, p_id uuid, p_featured boolean
)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  if p_featured is null then raise exception 'Valeur manquante'; end if;
  perform 1 from public.challenges
    where id = p_challenge and not archived and status in ('draft','published')
    for no key update;
  if not found then raise exception 'Édition non modifiable'; end if;

  case p_kind
    when 'qr' then
      update public.bonus_events set featured = p_featured
      where id = p_id and challenge_id = p_challenge;
    when 'automatic' then
      update public.automatic_bonuses set featured = p_featured
      where id = p_id and challenge_id = p_challenge;
    when 'group' then
      update public.challenges set group_bonus_featured = p_featured
      where id = p_challenge and id = p_id;
    else raise exception 'Type de bonus inconnu';
  end case;
  if not found then raise exception 'Bonus introuvable dans cette édition'; end if;
  insert into public.admin_audit(actor,action,target,detail)
  values (auth.uid(),'set_bonus_featured',p_id::text,
    jsonb_build_object('challenge_id',p_challenge,'kind',p_kind,'featured',p_featured));
end;
$$;

-- The feed contains only public-facing bonus metadata, never QR tokens.
-- An upcoming bonus may be promoted before its start date.
create function public.featured_bonuses(p_challenge uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with allowed as (
    select c.* from public.challenges c
    where c.id = p_challenge and not c.archived
      and c.ends_on >= (now() at time zone 'America/Toronto')::date
      and public.app_active()
      and (c.status = 'published' or (c.status = 'draft' and public.is_admin()))
  ), offers as (
    select e.id, 'qr'::text kind, e.title, e.description, e.points,
      e.starts_on, e.ends_on, null::uuid rule_id, null::text sport,
      null::text unit, null::numeric min_quantity, null::smallint[] weekdays,
      'once'::text frequency, null::integer min_members
    from public.bonus_events e join allowed c on c.id = e.challenge_id
    where e.featured and e.enabled
      and e.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select b.id, 'automatic', b.title, '', b.points, b.starts_on, b.ends_on,
      b.rule_id, r.label, r.unit, b.min_quantity, b.weekdays, b.frequency, null::integer
    from public.automatic_bonuses b join allowed c on c.id = b.challenge_id
    left join public.rules r on r.id = b.rule_id
    where b.featured and b.enabled
      and b.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select c.id, 'group', 'Bonus de groupe', '', c.group_bonus_points,
      c.starts_on, c.ends_on, null::uuid, null::text, null::text,
      null::numeric, null::smallint[], 'weekly', c.group_bonus_min_members
    from allowed c
    where c.group_bonus_featured and c.group_bonus_points > 0
  )
  select coalesce(jsonb_agg(to_jsonb(o) order by o.starts_on, o.title, o.kind, o.id), '[]'::jsonb)
  from offers o;
$$;

revoke execute on function public.admin_set_bonus_featured(uuid,text,uuid,boolean),
  public.featured_bonuses(uuid) from public,anon,authenticated;
grant execute on function public.admin_set_bonus_featured(uuid,text,uuid,boolean),
  public.featured_bonuses(uuid) to authenticated;

create or replace function public.my_dashboard_summary(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare mode text; own_team uuid; rows jsonb; uid uuid := auth.uid();
begin
  select c.team_scoring, m.team_id into mode, own_team
  from public.memberships m join public.challenges c on c.id = m.challenge_id
  where c.id = p_challenge and m.user_id = uid and public.app_active()
    and (c.status <> 'draft' or public.is_admin());
  if not found then return null; end if;
  rows := public.cached_ranking_members(p_challenge, p_week);
  return (
    with members as (
      select * from jsonb_to_recordset(rows) as m(
        id uuid, team_id uuid, points numeric, weekly_points numeric, quota_count bigint
      )
    )
    select jsonb_build_object(
      'quota_count', coalesce((select quota_count from members where id = uid), 0),
      'featured_bonuses', public.featured_bonuses(p_challenge),
      'team', case when own_team is null then null else (
        select jsonb_build_object(
          'team_id', own_team, 'mode', mode,
          'points', coalesce(case when mode = 'average' then avg(points) else sum(points) end, 0),
          'weekly_points', coalesce(case when mode = 'average' then avg(weekly_points) else sum(weekly_points) end, 0)
        ) from members where team_id = own_team
      ) end
    )
  );
end;
$$;

notify pgrst, 'reload schema';
commit;
