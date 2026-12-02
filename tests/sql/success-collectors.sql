begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.collect_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.collect_day',(now() at time zone 'America/Toronto')::date::text,true);
select set_config('test.collect_base',public.admin_save_success(current_setting('test.collect_c')::uuid,null,'Premier vélo','','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:bronze')::text,true);
select public.admin_save_success(current_setting('test.collect_c')::uuid,null,'Sortie quotidienne','','personal','activity_count',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily','star');
select public.admin_save_success(current_setting('test.collect_c')::uuid,null,'Tous actifs','','team','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','team');
select public.admin_save_success(current_setting('test.collect_c')::uuid,null,v.title,'',v.scope,'success_count',null,v.threshold,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],v.frequency,'trophy:gold')
from (values ('Collection 2','personal',2::numeric,'once'),('Collection 3','personal',3::numeric,'once'),('Collection 4','personal',4::numeric,'once'),('Collection équipe','team',3::numeric,'once'),('Collection quotidienne','personal',2::numeric,'daily')) v(title,scope,threshold,frequency);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.collect_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',current_setting('test.collect_day')::date-1,3);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.collect_c')::uuid,auth.uid(),current_date,0);
 if not exists(select 1 from jsonb_array_elements(j->'honors') h where h->>'label'='Collection 2' and h->>'activity_date'=(current_setting('test.collect_day')::date-1)::text) then raise exception 'Collector missing or wrong date: %',j->'honors';end if;
 if exists(select 1 from jsonb_array_elements(j->'honors') h where h->>'label' in ('Collection 3','Collection 4','Collection équipe')) then raise exception 'Repeated awards or collectors counted';end if;
 if (select count(*) from jsonb_array_elements(j->'honors') h where h->>'label'='Collection quotidienne')<>1 then raise exception 'Daily collector mismatch';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.collect_c')::uuid);
select public.join_team(current_setting('test.collect_c')::uuid,'team1');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.collect_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',current_setting('test.collect_day')::date,3);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.collect_c')::uuid,auth.uid(),current_date,0);
 if (select count(*) from jsonb_array_elements(j->'honors') h where h->>'label' in ('Collection 3','Collection équipe'))<>2 then raise exception 'Team collector missing: %',j->'honors';end if;
 if exists(select 1 from jsonb_array_elements(j->'honors') h where h->>'label'='Collection 4') then raise exception 'Collector counted itself or another collector';end if;
 if (select count(*) from jsonb_array_elements(public.my_dashboard_summary(current_setting('test.collect_c')::uuid,current_date)->'activity_feed') h where h->>'kind'='team_honor' and h->>'label'='Collection équipe')>1 then raise exception 'Duplicate team collector';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_success_enabled(current_setting('test.collect_c')::uuid,current_setting('test.collect_base')::uuid,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.collect_c')::uuid,auth.uid(),current_date,0);
 if exists(select 1 from jsonb_array_elements(j->'honors') h where h->>'label' in ('Collection 3','Collection 4','Collection équipe')) then raise exception 'Collector not recalculated after disable';end if;
end$$;
rollback;
