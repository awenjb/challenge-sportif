-- 041: accept a general public contact method, not only email.
-- Keep contact_email and the RPC parameter for backwards compatibility.
begin;
create or replace function public.admin_save_privacy_settings(p_organization text,p_contact_title text,p_contact_email text,p_hosting_region text,p_retention_policy text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if btrim(coalesce(p_organization,''))='' or btrim(coalesce(p_contact_title,''))='' or btrim(coalesce(p_contact_email,''))='' or btrim(coalesce(p_hosting_region,''))='' or btrim(coalesce(p_retention_policy,''))='' then raise exception 'Tous les renseignements de confidentialité doivent être complétés';end if;
 update public.privacy_settings set organization=btrim(p_organization),contact_title=btrim(p_contact_title),contact_email=btrim(p_contact_email),hosting_region=btrim(p_hosting_region),retention_policy=btrim(p_retention_policy),updated_at=now() where id=1;
 insert into public.admin_audit(actor,action,target) values(auth.uid(),'save_privacy_settings','1');
end$$;
notify pgrst,'reload schema';
commit;
