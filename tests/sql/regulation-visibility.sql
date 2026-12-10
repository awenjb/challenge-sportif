-- Visibility metadata must match the regulation reader and never disclose hidden rules.
begin;
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview) values
 ('10000000-0000-0000-0000-000000000991','Public avec règlement',current_date-1,current_date+10,'published','public',true,true),
 ('10000000-0000-0000-0000-000000000992','Privé avec règlement',current_date-1,current_date+10,'published','private',true,false),
 ('10000000-0000-0000-0000-000000000993','Sans aperçu',current_date-1,current_date+10,'published','public',true,false),
 ('10000000-0000-0000-0000-000000000994','Sans règlement',current_date-1,current_date+10,'published','public',true,true);
insert into public.event_invitation_codes(challenge_id,code) values('10000000-0000-0000-0000-000000000992','abcd1234abcd1234abcd1234abcd1234');
insert into public.memberships(challenge_id,user_id) values('10000000-0000-0000-0000-000000000992','00000000-0000-0000-0000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_event_regulation('10000000-0000-0000-0000-000000000991','Public');
select public.admin_save_event_regulation('10000000-0000-0000-0000-000000000992','Privé');
select public.admin_save_event_regulation('10000000-0000-0000-0000-000000000993','Sans aperçu');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if not exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') x where x->>'id'='10000000-0000-0000-0000-000000000991' and x->>'has_regulation'='true') then raise exception 'Public regulation flag missing';end if;
 if not exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') x where x->>'id'='10000000-0000-0000-0000-000000000993' and x->>'has_regulation'='false') then raise exception 'Hidden regulation flag leaked';end if;
 if public.event_invitation_preview('10000000-0000-0000-0000-000000000992','abcd1234abcd1234abcd1234abcd1234')->>'has_regulation' is distinct from 'true' then raise exception 'Valid invitation regulation flag missing';end if;
 if public.event_invitation_preview('10000000-0000-0000-0000-000000000992','wrong') is not null then raise exception 'Invalid invitation leaked';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if not exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') x where x->>'id'='10000000-0000-0000-0000-000000000992' and x->>'has_regulation'='true') then raise exception 'Private member flag missing';end if;
end$$;
reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
do $$declare j jsonb:=public.event_catalog();begin
 if not exists(select 1 from jsonb_array_elements(j) x where x->>'id'='10000000-0000-0000-0000-000000000991' and x->>'has_regulation'='true') then raise exception 'Public catalogue flag missing';end if;
 if (select count(*) from jsonb_array_elements(j) x where x->>'id' in ('10000000-0000-0000-0000-000000000992','10000000-0000-0000-0000-000000000993','10000000-0000-0000-0000-000000000994') and x->>'has_regulation'='false')<>3 then raise exception 'Hidden or empty regulation flag incorrect';end if;
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_event_regulation('10000000-0000-0000-0000-000000000991','');
do $$begin
 if not exists(select 1 from jsonb_array_elements(public.event_catalog()) x where x->>'id'='10000000-0000-0000-0000-000000000991' and x->>'has_regulation'='false') then raise exception 'Flag did not clear';end if;
end$$;
rollback;
