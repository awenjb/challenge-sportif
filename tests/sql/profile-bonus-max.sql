begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.cap_start',(date_trunc('week',current_date::timestamp)::date-7)::text,true);
select set_config('test.cap_c',public.admin_create_edition('Bonus cap CI',current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8,'')::text,true);
select public.admin_configure_group_bonus(current_setting('test.cap_c')::uuid,10,1,2);
select public.admin_create_automatic_bonus(current_setting('test.cap_c')::uuid,'Daily',null,0,5,current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8,array[1,3,5]::smallint[],'daily');
select public.admin_create_automatic_bonus(current_setting('test.cap_c')::uuid,'Once',null,0,3,current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8,array[2]::smallint[],'once');
select public.admin_set_automatic_bonus_enabled(public.admin_create_automatic_bonus(current_setting('test.cap_c')::uuid,'Disabled',null,0,99,current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8,array[1]::smallint[],'daily'),false);
select public.admin_create_bonus(current_setting('test.cap_c')::uuid,'QR','',7,current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8);
select public.admin_set_bonus_enabled(public.admin_create_bonus(current_setting('test.cap_c')::uuid,'Disabled QR','',99,current_setting('test.cap_start')::date,current_setting('test.cap_start')::date+8),false);
select public.admin_set_status(current_setting('test.cap_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
-- The fixture edition may have ended; enroll while its end date is in the future instead.
reset role;
insert into public.memberships(challenge_id,user_id) values(current_setting('test.cap_c')::uuid,'00000000-0000-0000-0000-000000000002');
set local role authenticated;
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.cap_c')::uuid,auth.uid(),current_date,0);
 -- 4 group days * 10 + 4 automatic days * 5 + 1 once * 3 + 1 QR * 7 = 70.
 if (j->'statistics'->>'bonus_max')::numeric is distinct from 70::numeric then raise exception 'Incorrect bonus ceiling: %',j;end if;
 if (j->>'bonus_total')::numeric is distinct from 0::numeric then raise exception 'Theoretical ceiling must not award points';end if;
 if public.participant_profile(current_setting('test.cap_c')::uuid,auth.uid(),current_date,50)->'statistics' is distinct from 'null'::jsonb then raise exception 'Ceiling must not repeat in later pages';end if;
end$$;
rollback;
