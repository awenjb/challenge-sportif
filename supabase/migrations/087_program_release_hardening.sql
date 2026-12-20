-- 087: release checks for program boundaries, read-only state and calendar limits.
begin;

-- Keep the event dates within the limits of the calendar and Excel editor,
-- including edits through legacy event settings. Existing classic challenges
-- are unaffected.
alter table public.challenges add constraint program_date_bounds check (
 case when event_type='program' then
  case when isfinite(starts_on) and isfinite(ends_on) then
   starts_on>=date '0001-01-01' and ends_on<=date '9999-12-31' and ends_on-starts_on<=3660
  else false end
 else true end
);
-- SQL time supports 24:00 and fractional seconds; our template/editor uses
-- HH:MM. Reject values that could not round trip through Excel.
alter table public.program_sessions add constraint program_time_minutes check (
 starts_at is null or (starts_at<time '24:00' and extract(second from starts_at)=0)
);

create or replace function training_private.validate_event()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.event_type is distinct from old.event_type then raise exception 'Le type d’événement est définitif';end if;
 if new.event_type='program' then
  -- No need to search the schedule for ordinary title, theme or ranking changes.
  if (new.starts_on is distinct from old.starts_on or new.ends_on is distinct from old.ends_on)
    and exists(select 1 from public.program_sessions s where s.challenge_id=new.id and (s.session_date<new.starts_on or s.session_date>new.ends_on))
    then raise exception 'Des séances se trouvent hors des nouvelles dates';end if;
  if old.status='draft' and new.status='published' and not exists(
    select 1 from public.program_sessions s where s.challenge_id=new.id and not s.is_rest and not s.cancelled)
    then raise exception 'Ajoute au moins une séance avant de publier';end if;
 end if;
 return new;
end$$;

create or replace function training_private.manage(p_challenge uuid)
returns public.challenges language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and event_type='program' for update;
 if not found or c.archived or c.status='closed' then raise exception 'Programme non modifiable';end if;
 -- Moderator assignment also takes the event lock; check again after waiting.
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 return c;
end$$;

create or replace function public.admin_program_set_ranking(p_challenge uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform training_private.manage(p_challenge);
 if p_enabled is null then raise exception 'Option invalide';end if;
 update public.challenges set program_ranking_enabled=p_enabled where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'program_ranking',p_challenge::text,jsonb_build_object('challenge_id',p_challenge,'enabled',p_enabled));
end$$;

-- Older clients and RPCs must not create classic challenge data in a program.
-- Keep deletion paths unchanged, so account/event deletion can still cascade.
create or replace function training_private.classic_only()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from public.challenges c where c.id=new.challenge_id and c.event_type='program') then
  raise exception 'Fonction réservée aux challenges classiques' using errcode='42501';
 end if;
 return new;
end$$;
do $$
declare tbl text;
begin
 foreach tbl in array array['teams','rules','activities','bonus_events','automatic_bonuses','collective_bonuses','event_successes'] loop
  execute format('create trigger classic_event_only before insert or update of challenge_id on public.%I for each row execute function training_private.classic_only()',tbl);
 end loop;
end$$;
create or replace function training_private.program_no_team()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.team_id is not null and exists(select 1 from public.challenges c where c.id=new.challenge_id and c.event_type='program') then
  raise exception 'Les programmes n’ont pas d’équipes' using errcode='42501';
 end if;
 return new;
end$$;
create trigger program_membership_no_team before insert or update of team_id,challenge_id on public.memberships
for each row execute function training_private.program_no_team();
revoke all on function training_private.classic_only(),training_private.program_no_team() from public,anon,authenticated;

-- Percentages shown to users must not round an incomplete program to 100%.
create or replace function training_private.results(p_challenge uuid)
returns table(user_id uuid,name text,planned integer,completed integer,partial integer,adherence numeric,rank bigint)
language sql stable security definer set search_path='' as $$
 with due as materialized (
  select id,target from public.program_sessions where challenge_id=p_challenge and not is_rest and not cancelled
   and session_date<=(now() at time zone 'America/Toronto')::date
 ), totals as (select count(*)::integer n from due),
 done as (
  select a.user_id,count(*) filter(where a.quantity>=d.target)::integer complete,
   count(*) filter(where a.quantity<d.target)::integer part,sum(least(1::numeric,a.quantity/d.target)) score
  from public.program_activities a join due d on d.id=a.session_id where a.challenge_id=p_challenge group by a.user_id
 ), scores as (
  select m.user_id,coalesce(m.display_name,p.display_name) name,t.n planned,coalesce(d.complete,0) completed,
   coalesce(d.part,0) partial,100*coalesce(d.score,0)/nullif(t.n,0) adherence
  from public.memberships m join public.profiles p on p.id=m.user_id cross join totals t
  left join done d on d.user_id=m.user_id where m.challenge_id=p_challenge and not p.suspended
 )
 select s.user_id,s.name,s.planned,s.completed,s.partial,
  case when s.completed<s.planned then least(99.99,round(s.adherence,2)) else round(s.adherence,2) end,
  case when s.adherence is not null then rank() over(order by s.adherence desc nulls last) end
 from scores s order by s.adherence desc nulls last,s.name,s.user_id
$$;

create or replace function public.release_schema_version() returns integer
language sql stable security invoker set search_path='' as $$ select 87 $$;
notify pgrst,'reload schema';
commit;
