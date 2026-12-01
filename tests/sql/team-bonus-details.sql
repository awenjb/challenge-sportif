begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Bonus équipe CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.edition')::uuid,10,1);
select public.admin_set_status(current_setting('test.edition')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Marche'),true);
select public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Marche quotidienne',current_setting('test.rule')::uuid,3,5,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily');
select set_config('test.event',public.admin_create_bonus(current_setting('test.edition')::uuid,'Rencontre sportive','',15,current_date-1,current_date+1)::text,true);
select set_config('test.token',(select e->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.edition')::uuid)) e where e->>'id'=current_setting('test.event')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Bonus CI');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.edition')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.edition')::uuid);
do $$begin
 if public.my_team_details(current_setting('test.edition')::uuid,current_date) is not null then raise exception 'Unteamed member can access bonuses';end if;
end$$;
select public.join_team(current_setting('test.edition')::uuid,current_setting('test.code'));
select public.claim_bonus(current_setting('test.token')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date-d,3,array['00000000-0000-0000-0000-000000000002'::uuid] from (values(0),(7)) v(d);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.edition')::uuid; d date:=(now() at time zone 'America/Toronto')::date; j jsonb;m jsonb;begin
 j:=public.my_team_details(c,d);
 select x into m from jsonb_array_elements(j->'members') x where x->>'id'='00000000-0000-0000-0000-000000000003';
 if jsonb_array_length(m->'bonus_rows') is distinct from 3 or (select sum((x->>'points')::numeric) from jsonb_array_elements(m->'bonus_rows') x) is distinct from 30::numeric then raise exception 'Weekly bonus detail mismatch: %',m;end if;
 if not exists(select 1 from jsonb_array_elements(m->'bonus_rows') x where x->>'label'='Rencontre sportive' and x->>'kind'='qr') then raise exception 'Missing named bonus';end if;
 if j::text like '%'||current_setting('test.token')||'%' then raise exception 'QR token leaked';end if;
 select x into m from jsonb_array_elements(public.my_team_details(c,d-7)->'members') x where x->>'id'='00000000-0000-0000-0000-000000000003';
 if jsonb_array_length(m->'bonus_rows') is distinct from 2 then raise exception 'Week filter wrong';end if;
 select x into m from jsonb_array_elements(j->'members') x where x->>'id'=auth.uid()::text;
 if m->'bonus_rows' is distinct from '[]'::jsonb then raise exception 'Empty member bonus mismatch';end if;
end$$;
rollback;
