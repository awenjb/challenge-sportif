begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Surbrillance CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.edition')::uuid,10,1);
select public.admin_set_status(current_setting('test.edition')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Marche'),true);
select public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Marche 3 km',current_setting('test.rule')::uuid,3,5,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily');
select public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Une fois',null,0,8,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once');
select public.admin_create_bonus(current_setting('test.edition')::uuid,'QR public','',15,current_date-1,current_date+1);
select public.admin_create_bonus(current_setting('test.edition')::uuid,'QR expiré','',15,current_date-10,current_date-7);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Bonus CI');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.edition')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.join_team(current_setting('test.edition')::uuid,current_setting('test.code'));
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select v.id::uuid,current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,v.q,array['00000000-0000-0000-0000-000000000002'::uuid] from (values ('50000000-0000-0000-0000-000000000001',1),('50000000-0000-0000-0000-000000000002',2),('50000000-0000-0000-0000-000000000003',4)) v(id,q);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;k jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);k:=public.my_activity_bonus_awards(c);
 if jsonb_array_length(k)<>3 or (j->>'bonus_total')::numeric<>23 then raise exception 'Bonus totals wrong';end if;
 if (select jsonb_array_length(a->'earned_bonuses') from jsonb_array_elements(j->'rows') a where a->>'id'='50000000-0000-0000-0000-000000000001') is distinct from 2 then raise exception 'First activity missing group/once awards';end if;
 if (select jsonb_array_length(a->'earned_bonuses') from jsonb_array_elements(j->'rows') a where a->>'id'='50000000-0000-0000-0000-000000000002') is distinct from 1 then raise exception 'Threshold crossing activity wrong';end if;
 if (select jsonb_array_length(a->'earned_bonuses') from jsonb_array_elements(j->'rows') a where a->>'id'='50000000-0000-0000-0000-000000000003') is distinct from 0 then raise exception 'Extra activity highlighted';end if;
 k:=public.qr_bonus_catalog(c);
 if jsonb_array_length(k)<>1 or k->0->>'title'<>'QR public' or (k->0)?'token' then raise exception 'QR catalog exposes token or expired bonus';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if jsonb_array_length(public.my_activity_bonus_awards(current_setting('test.edition')::uuid))<>0 then raise exception 'Other user awards leaked';end if;
 begin perform public.activity_bonus_awards(current_setting('test.edition')::uuid,'00000000-0000-0000-0000-000000000003');raise exception 'Internal helper callable' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
