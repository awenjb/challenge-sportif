-- 015: self-service display name changes only.
begin;
create function public.rename_my_profile(p_name text) returns text language plpgsql security definer set search_path='' as $$
declare n text:=regexp_replace(btrim(coalesce(p_name,'')),'[[:space:]]+',' ','g');
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 n:=btrim(n);
 if length(n)<1 or length(n)>60 or n~'[[:cntrl:]]' then raise exception 'Le nom doit contenir entre 1 et 60 caractères';end if;
 update public.profiles set display_name=n where id=auth.uid();
 if not found then raise exception 'Profil introuvable';end if;
 return n;
end$$;
revoke execute on function public.rename_my_profile(text) from public,anon,authenticated;
grant execute on function public.rename_my_profile(text) to authenticated;
notify pgrst,'reload schema';
commit;
