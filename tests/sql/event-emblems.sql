begin;
insert into public.challenges(id,name,starts_on,ends_on,status,listed,access_mode) values
 ('10000000-0000-0000-0000-000000000981','Clôturé visible CI',current_date-20,current_date-1,'closed',true,'public'),
 ('10000000-0000-0000-0000-000000000982','Clôturé masqué CI',current_date-20,current_date-1,'closed',false,'private');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 begin perform public.admin_set_event_emblem('10000000-0000-0000-0000-000000000981','flame:ruby');raise exception 'Unauthorized edit' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_event_emblem('10000000-0000-0000-0000-000000000981','flame:ruby');
do $$declare c uuid;begin
 begin perform public.admin_set_event_emblem('10000000-0000-0000-0000-000000000981','invalid');raise exception 'Invalid emblem accepted' using errcode='P0002';exception when check_violation then null;end;
 c:=public.admin_duplicate_event('10000000-0000-0000-0000-000000000981','Copie logo CI',current_date,current_date+20);
 if (select emblem from public.challenges where id=c) is distinct from 'flame:ruby' then raise exception 'Emblem not copied';end if;
end$$;
reset role;
set local role anon;
do $$declare j jsonb:=public.event_catalog();begin
 if not exists(select 1 from jsonb_array_elements(j) e where e->>'id'='10000000-0000-0000-0000-000000000981' and e->>'status'='closed' and e->>'emblem'='flame:ruby') then raise exception 'Public closed event or emblem missing';end if;
 if exists(select 1 from jsonb_array_elements(j) e where e->>'id'='10000000-0000-0000-0000-000000000982') then raise exception 'Hidden event leaked';end if;
end$$;
reset role;
rollback;
