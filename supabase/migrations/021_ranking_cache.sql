-- 021: shared, lazy ranking cache. No scheduled background task.
begin;

-- Revision changes transactionally with the source data. It is independent
-- of the challenge row so normal activity writes do not upgrade its lock.
create table public.ranking_revisions (
  challenge_id uuid primary key references public.challenges(id) on delete cascade,
  revision bigint not null default 1
);
create table public.ranking_cache (
  challenge_id uuid primary key references public.challenges(id) on delete cascade,
  week_start date not null,
  revision bigint not null,
  computed_at timestamptz not null,
  members jsonb not null
);
alter table public.ranking_revisions enable row level security;
alter table public.ranking_cache enable row level security;
revoke all on public.ranking_revisions, public.ranking_cache from public, anon, authenticated;

create function public.invalidate_ranking_cache(p_challenge uuid)
returns void language sql volatile security definer set search_path = '' as $$
  insert into public.ranking_revisions(challenge_id, revision)
  select id, 1 from public.challenges where id = p_challenge
  on conflict (challenge_id) do update
    set revision = public.ranking_revisions.revision + 1;
$$;

-- Transition tables collect changed rows so a bulk statement advances each
-- affected edition once, rather than updating the same revision for every row.
create function public.ranking_sources_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
declare edition_id uuid;
begin
  if tg_op = 'INSERT' then
    for edition_id in select distinct challenge_id from new_rows order by challenge_id loop
      perform public.invalidate_ranking_cache(edition_id);
    end loop;
  elsif tg_op = 'DELETE' then
    for edition_id in select distinct challenge_id from old_rows order by challenge_id loop
      perform public.invalidate_ranking_cache(edition_id);
    end loop;
  else
    for edition_id in
      select challenge_id from old_rows union select challenge_id from new_rows order by 1
    loop
      perform public.invalidate_ranking_cache(edition_id);
    end loop;
  end if;
  return null;
end;
$$;

do $$
declare source_table text;
begin
  foreach source_table in array array['activities','memberships','rules','bonus_claims','automatic_bonuses'] loop
    execute format(
      'create trigger ranking_inserted after insert on public.%I referencing new table as new_rows for each statement execute function public.ranking_sources_changed()',
      source_table
    );
    execute format(
      'create trigger ranking_updated after update on public.%I referencing old table as old_rows new table as new_rows for each statement execute function public.ranking_sources_changed()',
      source_table
    );
    execute format(
      'create trigger ranking_deleted after delete on public.%I referencing old table as old_rows for each statement execute function public.ranking_sources_changed()',
      source_table
    );
  end loop;
end;
$$;

create function public.ranking_group_config_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.group_bonus_points is distinct from old.group_bonus_points
     or new.group_bonus_min_members is distinct from old.group_bonus_min_members then
    perform public.invalidate_ranking_cache(new.id);
  end if;
  return new;
end;
$$;
create trigger ranking_group_config_changed
after update of group_bonus_points, group_bonus_min_members on public.challenges
for each row execute function public.ranking_group_config_changed();

-- Useful for the weekly/date queries and automatic bonus joins.
create index if not exists activities_challenge_rule_day
  on public.activities(challenge_id, rule_id, activity_date, user_id);
create index if not exists bonus_claims_challenge_user_day
  on public.bonus_claims(challenge_id, user_id, activity_date);

-- Compute all member metrics once; use the existing official scoring
-- and quota functions, so no second implementation of those rules.
create function public.compute_ranking_members(p_challenge uuid, p_week date)
returns jsonb language sql stable security definer set search_path = '' as $$
  with counts as (
    select a.user_id, count(*) n,
      count(*) filter (where a.activity_date >= p_week
        and a.activity_date < p_week + 7) wn
    from (
      select user_id, activity_date from public.activities where challenge_id = p_challenge
      union all
      select user_id, activity_date from public.bonus_claims where challenge_id = p_challenge
    ) a
    group by a.user_id
  ), quotas as (
    select * from public.quota_counts(p_challenge, null)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', s.user_id,
    'team_id', s.team_id,
    'points', s.points,
    'weekly_points', s.weekly_points,
    'activity_count', coalesce(c.n, 0),
    'weekly_activity_count', coalesce(c.wn, 0),
    'quota_count', coalesce(q.n, 0)
  )), '[]'::jsonb)
  from public.score_members(p_challenge, p_week) s
  left join counts c on c.user_id = s.user_id
  left join quotas q on q.user_id = s.user_id;
$$;

-- One bounded cache entry per edition. A miss takes an advisory lock
-- and checks again, avoiding simultaneous recomputations. The revision
-- is read before computing: a concurrent committed write invalidates
-- the result, even if it completes while the cache is being built.
create function public.cached_ranking_members(p_challenge uuid, p_week date)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare rev bigint; result jsonb; wk date;
begin
  wk := date_trunc('week', p_week::timestamp)::date;
  if wk is null then raise exception 'Semaine manquante'; end if;
  select c.members into result
  from public.ranking_cache c
  left join public.ranking_revisions r on r.challenge_id = c.challenge_id
  where c.challenge_id = p_challenge and c.week_start = wk
    and c.revision = coalesce(r.revision, 0)
    and c.computed_at > clock_timestamp() - interval '30 minutes';
  if found then return result; end if;

  perform pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:' || p_challenge::text, 0));
  select c.members into result
  from public.ranking_cache c
  left join public.ranking_revisions r on r.challenge_id = c.challenge_id
  where c.challenge_id = p_challenge and c.week_start = wk
    and c.revision = coalesce(r.revision, 0)
    and c.computed_at > clock_timestamp() - interval '30 minutes';
  if found then return result; end if;

  select coalesce((select revision from public.ranking_revisions where challenge_id = p_challenge), 0) into rev;
  result := public.compute_ranking_members(p_challenge, wk);
  insert into public.ranking_cache(challenge_id, week_start, revision, computed_at, members)
  values (p_challenge, wk, rev, clock_timestamp(), result)
  on conflict (challenge_id) do update set
    week_start = excluded.week_start, revision = excluded.revision,
    computed_at = excluded.computed_at, members = excluded.members
  where public.ranking_cache.revision <= excluded.revision;
  return result;
end;
$$;

revoke execute on function public.invalidate_ranking_cache(uuid),
  public.ranking_sources_changed(), public.ranking_group_config_changed(),
  public.compute_ranking_members(uuid,date),
  public.cached_ranking_members(uuid,date) from public, anon, authenticated;

-- Live names, team labels and scoring mode are not stored in the cache.
-- Every public RPC checks permissions before accessing cached data.
create function public.ranking_bundle(p_challenge uuid, p_week date)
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
      select m.id, p.display_name name, m.points, m.weekly_points,
        m.activity_count, m.weekly_activity_count, m.quota_count
      from members m join public.profiles p on p.id = m.id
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

create function public.my_dashboard_summary(p_challenge uuid, p_week date)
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

create function public.my_team_peers(p_challenge uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.display_name)
    order by p.display_name, p.id), '[]'::jsonb)
  from public.memberships own
  join public.challenges c on c.id = own.challenge_id
  join public.memberships m on m.challenge_id = own.challenge_id and m.team_id = own.team_id
  join public.profiles p on p.id = m.user_id
  where own.challenge_id = p_challenge and own.user_id = auth.uid()
    and m.user_id <> auth.uid() and not p.suspended and public.app_active()
    and (c.status <> 'draft' or public.is_admin());
$$;

revoke execute on function public.ranking_bundle(uuid,date),
  public.my_dashboard_summary(uuid,date), public.my_team_peers(uuid)
  from public, anon, authenticated;
grant execute on function public.ranking_bundle(uuid,date),
  public.my_dashboard_summary(uuid,date), public.my_team_peers(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
