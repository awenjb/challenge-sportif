begin;
insert into public.challenges(id,name,starts_on,ends_on,status,listed,access_mode,outsider_preview,archived) values
 ('10000000-0000-0000-0000-000000000991','Comptage privé CI',current_date-10,current_date-1,'closed',false,'private',false,true),
 ('10000000-0000-0000-0000-000000000992','Comptage public CI',current_date-1,current_date+10,'published',true,'public',true,false);
insert into public.memberships(challenge_id,user_id) values
 ('10000000-0000-0000-0000-000000000991','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000991','00000000-0000-0000-0000-000000000003');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if not exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') c where c->>'id'='10000000-0000-0000-0000-000000000991' and c->>'participant_count'='2') then raise exception 'Private enrolled event count missing';end if;
 if not exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') c where c->>'id'='10000000-0000-0000-0000-000000000992' and c->>'participant_count'='0') then raise exception 'Zero count missing';end if;
end$$;
reset role;
delete from public.memberships where challenge_id='10000000-0000-0000-0000-000000000991' and user_id='00000000-0000-0000-0000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if exists(select 1 from jsonb_array_elements(public.my_app_context()->'challenges') c where c->>'id'='10000000-0000-0000-0000-000000000991') then raise exception 'Hidden event leaked';end if;
end$$;
reset role;
set local role anon;
do $$begin
 if not exists(select 1 from jsonb_array_elements(public.event_catalog()) c where c->>'id'='10000000-0000-0000-0000-000000000992' and c->>'participant_count'='0') then raise exception 'Public count missing';end if;
 if exists(select 1 from jsonb_array_elements(public.event_catalog()) c where c->>'id'='10000000-0000-0000-0000-000000000991') then raise exception 'Hidden event leaked to anon';end if;
end$$;
reset role;
rollback;
