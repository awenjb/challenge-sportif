-- 082: Supabase Advisor follow-up (2026-12-07).
-- Keep the current RPC contracts; retire only unused legacy client entry points.
begin;

-- InitPlans: auth.uid() is constant within the statement, unlike can_log's
-- row-dependent arguments. Preserve the original policies and role assignments.
alter policy profile_read on public.profiles using (id = (select auth.uid()));
alter policy membership_read on public.memberships using (user_id = (select auth.uid()));
alter policy activity_read on public.activities using (user_id = (select auth.uid()));
alter policy activity_insert on public.activities with check (user_id = (select auth.uid()) and public.can_log(challenge_id,activity_date));
alter policy activity_update on public.activities using (user_id = (select auth.uid()) and public.can_log(challenge_id,activity_date))
 with check (user_id = (select auth.uid()) and public.can_log(challenge_id,activity_date));
alter policy activity_delete on public.activities using (user_id = (select auth.uid()) and public.can_log(challenge_id,activity_date));

-- The separate restrictive suspension guards are also statement-constant.
alter policy active_challenges on public.challenges using ((select public.app_active()));
alter policy active_rules on public.rules using ((select public.app_active()));
alter policy active_memberships on public.memberships using ((select public.app_active()));
alter policy active_activities on public.activities using ((select public.app_active()));

-- 011 and 021 created the same index. Keep the original; fail safely on drift.
do $$
declare original oid:=to_regclass('public.bonus_claims_challenge_user_date');
 duplicate oid:=to_regclass('public.bonus_claims_challenge_user_day');
begin
 if not exists(select 1 from pg_index where indexrelid=original and indisvalid and indisready) then
  raise exception 'Expected valid bonus_claims_challenge_user_date index not found';
 end if;
 if duplicate is not null then
  if regexp_replace(pg_get_indexdef(original),'^CREATE INDEX [^ ]+ ','') is distinct from
     regexp_replace(pg_get_indexdef(duplicate),'^CREATE INDEX [^ ]+ ','') then
   raise exception 'Bonus claim indexes differ; review before removing';
  end if;
  drop index public.bonus_claims_challenge_user_day;
 end if;
end$$;

-- Public privacy metadata is intentionally readable, but only these explicit
-- fields should be exposed even if columns are added in a later migration.
create or replace function public.get_privacy_settings() returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('organization',p.organization,'contact_title',p.contact_title,
 'contact_email',p.contact_email,'hosting_region',p.hosting_region,
 'retention_policy',p.retention_policy,'updated_at',p.updated_at)
 from public.privacy_settings p where p.id=1
$$;

-- Replaced by templates, consolidated rankings/account/team RPCs and new
-- bonus/achievement overloads. Keep definitions for server-side callers;
-- neither authenticated clients nor anonymous clients can invoke them.
revoke execute on function
 public.admin_create_challenge(text,date,date),
 public.admin_create_edition(text,date,date,text),
 public.admin_create_edition_v2(text,date,date,text,boolean,boolean,boolean),
 public.admin_create_edition_v3(text,date,date,text,text,boolean,boolean),
 public.admin_create_edition_v4(text,date,date,text,text,boolean,boolean,boolean,boolean,boolean),
 public.admin_set_group_bonus(uuid,numeric,integer),
 public.admin_update_rule(uuid,numeric,numeric,numeric),
 public.admin_snapshot(uuid,date),
 public.admin_activities_export_page(uuid,integer),
 public.admin_save_success(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text),
 public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text),
 public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text,boolean),
 public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean),
 public.automatic_bonus_rules(uuid),
 public.leaderboard(uuid,date,boolean),
 public.leaderboard_details(uuid,date,boolean),
 public.leaderboard_with_quotas(uuid,date,boolean),
 public.my_team(uuid),
 public.my_management_access(),
 public.my_deletion_request(),
 public.set_my_team_emblem(uuid,text),
 public.set_my_team_motto(uuid,text)
 from public,anon,authenticated;

-- The only intentional anonymous SECURITY DEFINER RPCs are the public
-- landing page, catalog, and privacy notice. Audit (don't silently change)
-- any unexpected grants or an unpinned search_path.
do $$
declare f record;
begin
 for f in select p.oid,p.proname,p.proconfig
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind='f' and p.prosecdef
 loop
  if has_function_privilege('anon',f.oid,'execute') and f.proname not in ('event_catalog','get_privacy_settings','get_site_home') then
   raise exception 'Unexpected anonymous SECURITY DEFINER function: %',f.oid::regprocedure;
  end if;
  if (has_function_privilege('anon',f.oid,'execute') or has_function_privilege('authenticated',f.oid,'execute'))
     and not exists(select 1 from unnest(f.proconfig) v where v in ('search_path=""','search_path=')) then
   raise exception 'Unpinned search_path for exposed function: %',f.oid::regprocedure;
  end if;
 end loop;
end$$;

create or replace function public.release_schema_version() returns integer
language sql stable security invoker set search_path='' as $$ select 82 $$;
notify pgrst,'reload schema';
commit;
