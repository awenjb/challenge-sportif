begin;
-- Six sporting entries and two rewards, without filling unused places.
select set_config('test.feed8_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.feed8_d',(now() at time zone 'America/Toronto')::date::text,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_success(current_setting('test.feed8_c')::uuid,null,'Succès équipe feed','','team','team_size',null,2,current_setting('test.feed8_d')::date-1,current_setting('test.feed8_d')::date+1,array[1,2,3,4,5,6,7]::smallint[],'once','team');
select public.admin_save_success(current_setting('test.feed8_c')::uuid,null,'Succès personnel feed','','personal','first_activity',null,1,current_setting('test.feed8_d')::date-1,current_setting('test.feed8_d')::date+1,array[1,2,3,4,5,6,7]::smallint[],'once','star');
select public.admin_save_collective_bonus(current_setting('test.feed8_c')::uuid,null,'Nouveau challenge feed','','team_size',null,2,50,current_setting('test.feed8_d')::date-1,current_setting('test.feed8_d')::date+1,array[1,2,3,4,5,6,7]::smallint[],'once',true,'all',2);
select set_config('test.feed8_qr',public.admin_create_bonus(current_setting('test.feed8_c')::uuid,'QR exclu','',5,current_setting('test.feed8_d')::date-1,current_setting('test.feed8_d')::date+1)::text,true);
select set_config('test.feed8_token',(select b->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.feed8_c')::uuid)) b where b->>'id'=current_setting('test.feed8_qr')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.feed8_c')::uuid);
select public.join_team(current_setting('test.feed8_c')::uuid,'team1');
select public.claim_bonus(current_setting('test.feed8_token')::uuid);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed8_c')::uuid,current_setting('test.feed8_d')::date);
 if jsonb_array_length(j->'activity_feed')<>3 then raise exception 'Sparse feed must not fill unused slots: %',j;end if;
 if not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='collective_bonus' and (e->>'points')::numeric=50) then raise exception 'Missing collective points entry';end if;
 if not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='team_honor') then raise exception 'Missing team honor';end if;
 if (j->>'bonus_total')::numeric<>5 then raise exception 'Individual bonus total changed';end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.feed8_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',current_setting('test.feed8_d')::date,3 from generate_series(1,10);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed8_c')::uuid,current_setting('test.feed8_d')::date);
 if jsonb_array_length(j->'activity_feed')<>8 then raise exception 'Eight entry limit: %',j;end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='activity')<>6 then raise exception 'Six activities required';end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind' in ('honor','team_honor','team_bonus','collective_bonus'))<>2 then raise exception 'Two rewards required';end if;
 if exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='bonus') then raise exception 'Ordinary bonus in feed';end if;
 if (select count(distinct e->>'id') from jsonb_array_elements(j->'activity_feed') e)<>8 then raise exception 'Duplicate entries';end if;
end$$;
rollback;
-- Old rewards remain eligible if they are the latest, without a seven-day cutoff.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.feed8_old',public.admin_create_edition('Feed old reward',current_date-20,current_date+7,'')::text,true);
select set_config('test.feed8_rule',(select id::text from public.rules where challenge_id=current_setting('test.feed8_old')::uuid and label='Marche'),true);
select public.admin_save_success(current_setting('test.feed8_old')::uuid,null,'Ancien succès','','personal','first_activity',null,1,current_date-15,current_date-8,array[1,2,3,4,5,6,7]::smallint[],'once','star');
select public.admin_set_status(current_setting('test.feed8_old')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.feed8_old')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.feed8_old')::uuid,auth.uid(),current_setting('test.feed8_rule')::uuid,current_date-9,1);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.feed8_old')::uuid,auth.uid(),current_setting('test.feed8_rule')::uuid,(now() at time zone 'America/Toronto')::date,1 from generate_series(1,10);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed8_old')::uuid,current_date);
 if jsonb_array_length(j->'activity_feed')<>7 or not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'label'='Ancien succès') then raise exception 'Latest reward should remain visible: %',j;end if;
end$$;
rollback;
