-- 023: configurable weekly group bonus frequency, at most one award per day.
begin;

alter table public.challenges
  add column group_bonus_weekly_limit integer not null default 1
  check (group_bonus_weekly_limit between 1 and 7);

-- Existing scores are preserved with the default limit of one.
-- Earliest eligible distinct dates win, so the existing activity award,
-- profile, team details and timeline functions can keep their date keys.
create or replace function public.group_bonus_days(p_challenge uuid)
returns table(user_id uuid,activity_date date,points numeric)
language sql stable security definer set search_path = '' as $$
  with eligible_days as (
    select distinct a.user_id, a.activity_date,
      c.group_bonus_points, c.group_bonus_weekly_limit
    from public.activities a
    join public.challenges c on c.id = a.challenge_id
    where a.challenge_id = p_challenge and c.group_bonus_points > 0
      and cardinality(a.group_member_ids) >= c.group_bonus_min_members
  ), numbered as (
    select d.*, row_number() over (
      partition by d.user_id, date_trunc('week', d.activity_date::timestamp)
      order by d.activity_date
    ) as award_number
    from eligible_days d
  )
  select n.user_id, n.activity_date, n.group_bonus_points
  from numbered n
  where n.award_number <= n.group_bonus_weekly_limit;
$$;

-- Keep the existing three-argument RPC for older clients.
-- Points and minimum teammates keep their historical locking rule;
-- only the frequency may be changed after group declarations exist.
create function public.admin_configure_group_bonus(
  p_challenge uuid, p_points numeric, p_min_members integer, p_weekly_limit integer
)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.challenges%rowtype;
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  if p_points is null or p_min_members is null
     or p_weekly_limit is null or p_weekly_limit not between 1 and 7 then
    raise exception 'Paramètres invalides : limite de 1 à 7 jours par semaine';
  end if;
  select * into c from public.challenges
  where id = p_challenge and not archived and status in ('draft','published')
  for update;
  if not found then raise exception 'Édition clôturée ou introuvable'; end if;

  if p_points is distinct from c.group_bonus_points
     or p_min_members is distinct from c.group_bonus_min_members then
    perform public.admin_set_group_bonus(p_challenge,p_points,p_min_members);
  end if;

  if p_weekly_limit is distinct from c.group_bonus_weekly_limit then
    update public.challenges set group_bonus_weekly_limit = p_weekly_limit
    where id = p_challenge;
    insert into public.admin_audit(actor,action,target,detail)
    values (auth.uid(),'set_group_bonus_weekly_limit',p_challenge::text,
      jsonb_build_object('previous',c.group_bonus_weekly_limit,'limit',p_weekly_limit));
  end if;
end;
$$;
revoke execute on function public.admin_configure_group_bonus(uuid,numeric,integer,integer)
from public,anon,authenticated;
grant execute on function public.admin_configure_group_bonus(uuid,numeric,integer,integer)
to authenticated;

drop trigger ranking_group_config_changed on public.challenges;
create or replace function public.ranking_group_config_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.group_bonus_points is distinct from old.group_bonus_points
     or new.group_bonus_min_members is distinct from old.group_bonus_min_members
     or new.group_bonus_weekly_limit is distinct from old.group_bonus_weekly_limit then
    perform public.invalidate_ranking_cache(new.id);
  end if;
  return new;
end;
$$;
create trigger ranking_group_config_changed
after update of group_bonus_points, group_bonus_min_members, group_bonus_weekly_limit on public.challenges
for each row execute function public.ranking_group_config_changed();

create or replace function public.featured_bonuses(p_challenge uuid)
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
      'once'::text frequency, null::integer min_members, null::integer weekly_limit
    from public.bonus_events e join allowed c on c.id = e.challenge_id
    where e.featured and e.enabled
      and e.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select b.id, 'automatic', b.title, '', b.points, b.starts_on, b.ends_on,
      b.rule_id, r.label, r.unit, b.min_quantity, b.weekdays, b.frequency, null::integer, null::integer
    from public.automatic_bonuses b join allowed c on c.id = b.challenge_id
    left join public.rules r on r.id = b.rule_id
    where b.featured and b.enabled
      and b.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select c.id, 'group', 'Bonus de groupe', '', c.group_bonus_points,
      c.starts_on, c.ends_on, null::uuid, null::text, null::text,
      null::numeric, null::smallint[], 'weekly', c.group_bonus_min_members, c.group_bonus_weekly_limit
    from allowed c
    where c.group_bonus_featured and c.group_bonus_points > 0
  )
  select coalesce(jsonb_agg(to_jsonb(o) order by o.starts_on, o.title, o.kind, o.id), '[]'::jsonb)
  from offers o;
$$;

notify pgrst, 'reload schema';
commit;
