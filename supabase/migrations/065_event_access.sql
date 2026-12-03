-- 065: event access and discovery; old events retain their public behaviour.
begin;
alter table public.challenges add column if not exists access_mode text not null default 'public' check(access_mode in ('public','private'));
alter table public.challenges add column if not exists listed boolean not null default true;
alter table public.challenges add column if not exists outsider_preview boolean not null default true;
alter table public.challenges add column if not exists registration_open boolean not null default true;
create table if not exists public.event_invitation_codes(
 challenge_id uuid primary key references public.challenges(id) on delete cascade,
 code text not null unique default replace(gen_random_uuid()::text,'-','')
);
alter table public.event_invitation_codes enable row level security;
revoke all on public.event_invitation_codes from public,anon,authenticated;
create or replace function public.event_can_read(p_challenge uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and
 (public.can_manage_event(c.id) or (c.status<>'draft' and
 ((c.access_mode='public' and c.listed and c.outsider_preview) or exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid())))))
$$;
create or replace function public.event_can_enter(p_challenge uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and
 (public.can_manage_event(c.id) or (c.status<>'draft' and (c.access_mode='public' or exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid())))))
$$;
revoke execute on function public.event_can_read(uuid),public.event_can_enter(uuid) from public,anon,authenticated;
grant execute on function public.event_can_read(uuid),public.event_can_enter(uuid) to authenticated;
drop policy if exists challenge_read on public.challenges;
create policy challenge_read on public.challenges for select to authenticated using(public.event_can_read(id));
do $$
declare t record;
begin
 for t in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind in ('r','p') and c.relrowsecurity
  and c.relname<>'event_invitation_codes' and exists(select 1 from pg_attribute a where a.attrelid=c.oid and a.attname='challenge_id' and not a.attisdropped)
 loop
  execute format('drop policy if exists event_visibility_guard on public.%I',t.relname);
  execute format('create policy event_visibility_guard on public.%I as restrictive for select to authenticated using(public.event_can_read(challenge_id))',t.relname);
 end loop;
end$$;
create or replace function public.my_app_context() returns jsonb language sql stable security definer set search_path='' as $$
 with me as (select p.id,p.display_name,p.suspended,public.is_admin() is_admin from public.profiles p where p.id=auth.uid()),
 access as materialized (select m.challenge_id from public.event_moderators m join me p on p.id=m.user_id where not p.suspended)
 select jsonb_build_object('profile',jsonb_build_object('display_name',p.display_name,'suspended',p.suspended),'is_admin',p.is_admin,
 'event_ids',coalesce((select jsonb_agg(a.challenge_id order by a.challenge_id) from access a),'[]'::jsonb),
 'challenges',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('enrolled',m.user_id is not null) order by c.starts_on desc,c.id)
 from public.challenges c left join public.memberships m on m.challenge_id=c.id and m.user_id=p.id
 where not p.suspended and (p.is_admin or exists(select 1 from access a where a.challenge_id=c.id)
 or (c.status<>'draft' and (m.user_id is not null or (c.access_mode='public' and c.listed and not c.archived))))),'[]'::jsonb))
 from me p
$$;
create or replace function public.event_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'status',c.status,'participant_count',(select count(*) from public.memberships m where m.challenge_id=c.id)) order by c.starts_on,c.id),'[]'::jsonb)
 from public.challenges c where c.listed and not c.archived and c.status='published' and c.ends_on>=(now() at time zone 'America/Toronto')::date
$$;
create or replace function public.admin_event_access(p_challenge uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('code',i.code) from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id where c.id=p_challenge);
end$$;
create or replace function public.admin_configure_event_access(p_challenge uuid,p_mode text,p_listed boolean,p_preview boolean,p_registration boolean,p_rotate boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_mode is null or p_mode not in ('public','private') or p_listed is null or p_preview is null or p_registration is null then raise exception 'Configuration invalide';end if;
 update public.challenges set access_mode=p_mode,listed=p_listed,outsider_preview=p_preview and p_mode='public',registration_open=p_registration where id=p_challenge;
 if not found then raise exception 'Événement introuvable';end if;
 if p_mode='private' then
  insert into public.event_invitation_codes(challenge_id) values(p_challenge) on conflict(challenge_id) do nothing;
  if p_rotate then update public.event_invitation_codes set code=replace(gen_random_uuid()::text,'-','') where challenge_id=p_challenge;end if;
 else delete from public.event_invitation_codes where challenge_id=p_challenge;end if;
 return public.admin_event_access(p_challenge);
end$$;
create or replace function public.enroll(p_challenge uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 if exists(select 1 from public.memberships m where m.challenge_id=p_challenge and m.user_id=auth.uid()) then return;end if;
 perform 1 from public.challenges c where c.id=p_challenge and c.status='published' and not c.archived and c.registration_open and c.access_mode='public' and c.ends_on>=(now() at time zone 'America/Toronto')::date for share;
 if not found then raise exception 'Inscription fermée ou invitation requise';end if;
 insert into public.memberships(challenge_id,user_id) values(p_challenge,auth.uid()) on conflict do nothing;
end$$;
create or replace function public.event_invitation_preview(p_event uuid,p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()))
 from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where public.app_active() and c.status='published' and not c.archived and
 (exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) or (c.registration_open and c.ends_on>=(now() at time zone 'America/Toronto')::date))
 and ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
$$;
create or replace function public.accept_event_invitation(p_event uuid,p_code text) returns uuid language plpgsql security definer set search_path='' as $$
declare cid uuid;
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 select c.id into cid from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where c.status='published' and not c.archived and
 ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
 for share of c;
 if cid is null then raise exception 'Invitation invalide';end if;
 if public.event_invitation_preview(cid,p_code) is null then raise exception 'Inscription fermée ou invitation invalide';end if;
 insert into public.memberships(challenge_id,user_id) values(cid,auth.uid()) on conflict do nothing;
 return cid;
end$$;
create or replace function public.inspect_bonus(p_token uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('title',e.title,'description',e.description,'points',e.points,'challenge_id',c.id,'challenge_name',c.name,'starts_on',e.starts_on,'ends_on',e.ends_on,
 'claimed',exists(select 1 from public.bonus_claims b where b.event_id=e.id and b.user_id=auth.uid()),
 'eligible',e.enabled and (now() at time zone 'America/Toronto')::date between e.starts_on and e.ends_on and public.can_log(c.id,(now() at time zone 'America/Toronto')::date))
 from public.bonus_events e join public.challenges c on c.id=e.challenge_id where e.token=p_token and public.app_active() and c.status<>'draft' and public.event_can_read(c.id)
$$;
-- Guard legacy SECURITY DEFINER RPCs too; the private schema is not exposed.
create schema if not exists event_private;
revoke all on schema event_private from public,anon,authenticated;
do $$
declare f record; arglist text; gate text; call_sql text; body text; volatility text;
begin
 for f in select p.oid,p.proname,p.proretset,p.prorettype,p.provolatile,p.pronargs,
   pg_get_function_arguments(p.oid) args,pg_get_function_identity_arguments(p.oid) identity_args,
   pg_get_function_result(p.oid) result_type,
   exists(select 1 from pg_proc q join pg_namespace z on z.oid=q.pronamespace where z.nspname='event_private' and q.proname=p.proname and q.proargtypes=p.proargtypes) already_wrapped
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.prokind='f' and p.prosecdef and p.proargnames[1]='p_challenge'
   and has_function_privilege('authenticated',p.oid,'execute')
   and left(p.proname,6)<>'admin_'
   and p.proname not in ('can_manage_event','can_log','event_can_read','event_can_enter','enroll','event_feed_page','set_feed_reaction')
 loop
  select string_agg('$'||i,',' order by i) into arglist from generate_series(1,f.pronargs) i;
  gate:=case when f.proname in ('my_edition_context','team_invitation_preview','accept_team_invitation','create_team','join_team') then 'event_can_enter' else 'event_can_read' end;
  call_sql:=format('event_private.%I(%s)',f.proname,coalesce(arglist,''));
  body:=format('begin if exists(select 1 from public.challenges c where c.id=$1 and (c.access_mode=''private'' or not c.listed or not c.outsider_preview)) and not public.%I($1) then raise exception ''Accès à cet événement refusé'' using errcode=''42501''; end if; ',gate);
  body:=body||case when f.proretset then 'return query select * from '||call_sql||'; ' when f.prorettype='void'::regtype then 'perform '||call_sql||'; return; ' else 'return '||call_sql||'; ' end||'end';
  volatility:=case f.provolatile when 's' then 'stable' when 'i' then 'immutable' else 'volatile' end;
  if not f.already_wrapped then execute format('alter function public.%I(%s) set schema event_private',f.proname,f.identity_args);end if;
  execute format('revoke all on function event_private.%I(%s) from public,anon,authenticated',f.proname,f.identity_args);
  execute format('create or replace function public.%I(%s) returns %s language plpgsql %s security definer set search_path='''' as %L',f.proname,f.args,f.result_type,volatility,body);
  execute format('revoke all on function public.%I(%s) from public,anon,authenticated',f.proname,f.identity_args);
  execute format('grant execute on function public.%I(%s) to authenticated',f.proname,f.identity_args);
 end loop;
end$$;
revoke execute on function public.event_catalog(),public.admin_event_access(uuid),public.admin_configure_event_access(uuid,text,boolean,boolean,boolean,boolean),public.event_invitation_preview(uuid,text),public.accept_event_invitation(uuid,text) from public,anon,authenticated;
grant execute on function public.event_catalog() to anon,authenticated;
grant execute on function public.admin_event_access(uuid),public.admin_configure_event_access(uuid,text,boolean,boolean,boolean,boolean),public.event_invitation_preview(uuid,text),public.accept_event_invitation(uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
