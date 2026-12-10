-- 083: optional per-event regulation; readers never access the storage table directly.
begin;
create table if not exists public.event_regulations(
 challenge_id uuid primary key references public.challenges(id) on delete cascade,
 body text not null check(char_length(body)<=12000),
 updated_at timestamptz not null default now()
);
alter table public.event_regulations enable row level security;
revoke all on public.event_regulations from public,anon,authenticated;

-- Public catalog previews are intentionally readable without signing in.
-- Signed-in users must respect the normal event visibility rules, or present
-- a valid private invitation before joining. Return NULL for denied access,
-- and an empty string for an accessible event with no customized regulation.
create or replace function public.get_event_regulation(p_challenge uuid,p_code text default null)
returns text language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then
  if not exists(select 1 from public.challenges c where c.id=p_challenge and c.listed and not c.archived and c.access_mode='public' and c.outsider_preview and c.status in ('published','closed')) then return null;end if;
 elsif not public.app_active() then
  return null;
 elsif not public.event_can_read(p_challenge) then
  if p_code is null or not exists(select 1 from public.challenges c where c.id=p_challenge and c.access_mode='private') or (public.event_invitation_preview(p_challenge,p_code)->>'id') is distinct from p_challenge::text then return null;end if;
 end if;
 return coalesce((select r.body from public.event_regulations r where r.challenge_id=p_challenge),'');
end$$;

-- Keep the same event-scoped management rights and lifecycle lock as other
-- event settings. Updates are audited without copying the full text.
create or replace function public.admin_save_event_regulation(p_challenge uuid,p_body text)
returns text language plpgsql security definer set search_path='' as $$
declare body_text text:=btrim(coalesce(p_body,''));
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 if body_text ~ '^[[:space:]]*$' then body_text:='';end if;
 if char_length(body_text)>12000 then raise exception 'Le règlement ne peut pas dépasser 12 000 caractères';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if body_text='' then
  delete from public.event_regulations where challenge_id=p_challenge;
 else
  insert into public.event_regulations(challenge_id,body) values(p_challenge,body_text)
  on conflict(challenge_id) do update set body=excluded.body,updated_at=now();
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_event_regulation',p_challenge::text,jsonb_build_object('challenge_id',p_challenge,'has_regulation',body_text<>''));
 return body_text;
end$$;
revoke all on function public.get_event_regulation(uuid,text),public.admin_save_event_regulation(uuid,text) from public,anon,authenticated;
grant execute on function public.get_event_regulation(uuid,text) to anon,authenticated;
grant execute on function public.admin_save_event_regulation(uuid,text) to authenticated;

create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 83 $$;
notify pgrst,'reload schema';
commit;
