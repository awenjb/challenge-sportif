begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.declare_c',public.admin_create_edition('Group declarations CI',current_date-14,current_date+7,'')::text,true);
select public.admin_configure_group_bonus(current_setting('test.declare_c')::uuid,0,2,1);
select public.admin_set_status(current_setting('test.declare_c')::uuid,'published');
select set_config('test.declare_r',(select id::text from public.rules where challenge_id=current_setting('test.declare_c')::uuid and label='Marche'),true);
select set_config('test.declare_day',(now() at time zone 'America/Toronto')::date::text,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.declare_c')::uuid);
select public.create_team(current_setting('test.declare_c')::uuid,'Déclarations CI');
select set_config('test.declare_code',(select invite_code from public.my_team(current_setting('test.declare_c')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.declare_c')::uuid);
select public.join_team(current_setting('test.declare_c')::uuid,current_setting('test.declare_code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
values(current_setting('test.declare_c')::uuid,auth.uid(),current_setting('test.declare_r')::uuid,current_setting('test.declare_day')::date,2,array['00000000-0000-0000-0000-000000000002'::uuid]);
do $$declare j jsonb;c uuid:=current_setting('test.declare_c')::uuid;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'bonus_total')::numeric<>0 or j->'best_friend' is distinct from jsonb_build_object('name','Cycliste','activities',1) then raise exception 'Disabled bonus declaration failed: %',j;end if;
 if not (j->'rows'->0->>'is_group')::boolean then raise exception 'Group flag missing';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_configure_group_bonus(current_setting('test.declare_c')::uuid,10,2,1);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
values(current_setting('test.declare_c')::uuid,auth.uid(),current_setting('test.declare_r')::uuid,current_setting('test.declare_day')::date,2,array['00000000-0000-0000-0000-000000000002'::uuid]);
do $$declare j jsonb;c uuid:=current_setting('test.declare_c')::uuid;r uuid:=current_setting('test.declare_r')::uuid;d date:=current_setting('test.declare_day')::date;peer uuid:='00000000-0000-0000-0000-000000000002';begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'bonus_total')::numeric<>0 or j->'best_friend' is distinct from jsonb_build_object('name','Cycliste','activities',2) then raise exception 'Below-minimum declaration failed: %',j;end if;
 if jsonb_array_length(public.my_activity_bonus_awards(c))<>0 then raise exception 'Ineligible award';end if;
 begin insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids) values(c,auth.uid(),r,d,2,array[peer,peer]);raise exception 'Duplicate accepted' using errcode='P0002';exception when raise_exception then null;end;
 begin insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids) values(c,auth.uid(),r,d,2,array[auth.uid()]);raise exception 'Self accepted' using errcode='P0002';exception when raise_exception then null;end;
 begin insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids) values(c,auth.uid(),r,d,2,array['00000000-0000-0000-0000-000000000001'::uuid]);raise exception 'Non-teammate accepted' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_configure_group_bonus(current_setting('test.declare_c')::uuid,10,1,1);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare j jsonb;c uuid:=current_setting('test.declare_c')::uuid;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'bonus_total')::numeric<>10 or jsonb_array_length(public.my_activity_bonus_awards(c))<>1 then raise exception 'Eligible daily cap incorrect: %',j;end if;
end$$;
rollback;
