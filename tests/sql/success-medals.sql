begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.medal_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.medal_a',public.admin_save_success(current_setting('test.medal_c')::uuid,null,'Vélo or','','personal','first_activity','20000000-0000-0000-0000-000000000001',1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:gold')::text,true);
select set_config('test.medal_b',public.admin_save_success(current_setting('test.medal_c')::uuid,null,'Impossible','','personal','activity_count',null,1000,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','crown:silver')::text,true);
select set_config('test.medal_other',public.admin_create_edition('Médailles isolées',current_date-7,current_date+7,'')::text,true);
select public.admin_set_moderator_events('00000000-0000-0000-0000-000000000003',array[current_setting('test.medal_c')::uuid]);
do $$begin
 begin perform public.admin_save_success(current_setting('test.medal_c')::uuid,null,'Invalid','','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:fake');raise exception 'Invalid medal accepted' using errcode='P0002';exception when check_violation then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.medal_c')::uuid;j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if jsonb_array_length(j->'success_catalog') is distinct from 2 or jsonb_array_length(j->'honors') is distinct from 1 then raise exception 'Collection mismatch: %',j;end if;
 if j->'honors'->0->>'icon' is distinct from 'sport-bike:gold' then raise exception 'Medal missing';end if;
 begin perform public.admin_delete_success(c,current_setting('test.medal_a')::uuid);raise exception 'Participant deletion' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 begin perform public.admin_delete_success(current_setting('test.medal_other')::uuid,current_setting('test.medal_a')::uuid);raise exception 'Cross-event deletion' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.enroll(current_setting('test.medal_c')::uuid);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.medal_c')::uuid,'00000000-0000-0000-0000-000000000002',current_date,0);
 if j->'success_catalog' is distinct from '[]'::jsonb or j->'honors' is distinct from '[]'::jsonb then raise exception 'Other-team collection exposed';end if;
end$$;
select public.admin_set_success_enabled(current_setting('test.medal_c')::uuid,current_setting('test.medal_b')::uuid,false);
select public.admin_delete_success(current_setting('test.medal_c')::uuid,current_setting('test.medal_a')::uuid);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.medal_c')::uuid,auth.uid(),current_date,0);
 if j->'success_catalog' is distinct from '[]'::jsonb or j->'honors' is distinct from '[]'::jsonb or (j->>'points')::numeric is distinct from 20 then raise exception 'Deletion/disable affected score or collection: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.admin_set_status(current_setting('test.medal_c')::uuid,'closed');
do $$begin
 begin perform public.admin_delete_success(current_setting('test.medal_c')::uuid,current_setting('test.medal_b')::uuid);raise exception 'Closed deletion' using errcode='P0002';exception when raise_exception then null;end;
end$$;
rollback;
