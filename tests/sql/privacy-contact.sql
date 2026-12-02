begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 perform public.admin_save_privacy_settings('Responsable','Créateur du site','Formulaire de contact : https://example.test/contact','Canada','Durée de conservation');
 if public.get_privacy_settings()->>'contact_email' is distinct from 'Formulaire de contact : https://example.test/contact' then raise exception 'Generic contact not saved';end if;
 begin
 perform public.admin_save_privacy_settings('Responsable','Créateur du site','   ','Canada','Durée de conservation');
 raise exception 'Blank contact accepted' using errcode='P0002';
 exception when raise_exception then null;
 end;
 perform public.admin_save_privacy_settings('Responsable','Créateur du site','privacy@example.test','Canada','Durée de conservation');
 if public.get_privacy_settings()->>'contact_email' is distinct from 'privacy@example.test' then raise exception 'Legacy email contact not saved';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 begin
 perform public.admin_save_privacy_settings('Responsable','Créateur du site','Autre contact','Canada','Durée de conservation');
 raise exception 'Non-admin contact update allowed' using errcode='P0002';
 exception when raise_exception then null;
 end;
end$$;
rollback;
