begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.order_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.order_other',public.admin_create_edition('Autre ordre',current_date-7,current_date+7,'')::text,true);
select set_config('test.order_a',public.admin_save_success(current_setting('test.order_c')::uuid,null,'Z vélo','','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:gold')::text,true);
select set_config('test.order_b',public.admin_save_success(current_setting('test.order_c')::uuid,null,'A marche','','personal','activity_count',null,1000,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-walk:silver')::text,true);
select public.admin_set_moderator_events('00000000-0000-0000-0000-000000000003',array[current_setting('test.order_c')::uuid]);
do $$begin
 if public.admin_successes(current_setting('test.order_c')::uuid)->0->>'id' is distinct from current_setting('test.order_a') then raise exception 'New successes not appended';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.admin_move_success(current_setting('test.order_c')::uuid,current_setting('test.order_b')::uuid,-1);
-- At first position, another up operation is a no-op.
select public.admin_move_success(current_setting('test.order_c')::uuid,current_setting('test.order_b')::uuid,-1);
do $$declare c uuid:=current_setting('test.order_c')::uuid;begin
 if public.admin_successes(c)->0->>'id' is distinct from current_setting('test.order_b') then raise exception 'Move failed';end if;
 begin perform public.admin_move_success(current_setting('test.order_other')::uuid,current_setting('test.order_a')::uuid,1);raise exception 'Cross-event move' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.admin_move_success(c,current_setting('test.order_a')::uuid,0);raise exception 'Invalid direction' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.order_c')::uuid;j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if j->'success_catalog'->0->>'id' is distinct from current_setting('test.order_b') or j->'success_catalog'->1->>'id' is distinct from current_setting('test.order_a') then raise exception 'Collection order mismatch';end if;
 if (j->>'points')::numeric is distinct from 20 then raise exception 'Scores changed';end if;
 begin perform public.admin_move_success(c,current_setting('test.order_a')::uuid,-1);raise exception 'Participant reorder allowed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.admin_move_success(current_setting('test.order_c')::uuid,current_setting('test.order_b')::uuid,1);
select public.admin_set_success_enabled(current_setting('test.order_c')::uuid,current_setting('test.order_a')::uuid,false);
select public.admin_set_success_enabled(current_setting('test.order_c')::uuid,current_setting('test.order_a')::uuid,true);
do $$begin
 if public.admin_successes(current_setting('test.order_c')::uuid)->0->>'id' is distinct from current_setting('test.order_a') then raise exception 'Down/enable changed order';end if;
end$$;
select public.admin_set_status(current_setting('test.order_c')::uuid,'closed');
do $$begin
 begin perform public.admin_move_success(current_setting('test.order_c')::uuid,current_setting('test.order_a')::uuid,1);raise exception 'Closed reorder allowed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
rollback;
