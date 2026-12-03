begin;
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview) values
 ('10000000-0000-0000-0000-000000000965','Privé CI',current_date-1,current_date+10,'published','private',false,false),
 ('10000000-0000-0000-0000-000000000966','Public non répertorié CI',current_date-1,current_date+10,'published','public',false,true);
insert into public.event_invitation_codes(challenge_id,code) values('10000000-0000-0000-0000-000000000965','abcdef0123456789abcdef0123456789');
insert into public.memberships(challenge_id,user_id) values('10000000-0000-0000-0000-000000000965','00000000-0000-0000-0000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000965';begin
 if exists(select 1 from public.challenges where id in (c,'10000000-0000-0000-0000-000000000966')) then raise exception 'Hidden RLS leak';end if;
 if public.event_catalog()::text like '%Privé CI%' or public.my_app_context()::text like '%Privé CI%' then raise exception 'Private catalogue leak';end if;
 begin perform public.enroll(c);raise exception 'Private enrollment accepted' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.ranking_bundle(c,current_date);raise exception 'Private ranking exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);raise exception 'Private profile exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.ranking_bundle('10000000-0000-0000-0000-000000000966',current_date);raise exception 'Unlisted ranking exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 if public.event_invitation_preview(c,'wrong') is not null then raise exception 'Invalid invitation';end if;
 if public.event_invitation_preview(null,'abcdef0123456789abcdef0123456789')->>'id' is distinct from c::text then raise exception 'Invitation preview missing';end if;
end$$;
select public.accept_event_invitation(null,'abcdef0123456789abcdef0123456789');
do $$declare c uuid:='10000000-0000-0000-0000-000000000965';begin
 if not exists(select 1 from public.challenges where id=c) or public.ranking_bundle(c,current_date) is null then raise exception 'Member access missing';end if;
 if public.my_app_context()::text not like '%Privé CI%' then raise exception 'Member event missing';end if;
end$$;
reset role;
rollback;
