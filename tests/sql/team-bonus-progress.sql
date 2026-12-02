begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.progress_start',(date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-14)::text,true);
select set_config('test.progress_c',public.admin_create_edition('Team bonus progress CI',current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'')::text,true);
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Weekly','weekly_days',3,10,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily');
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Streak','streak',3,5,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily');
select set_config('test.progress_b',public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Team','team_points',1,20,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily',true)::text,true);
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Hidden','team_points',1000000,20,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily',false);
select public.admin_set_status(current_setting('test.progress_c')::uuid,'published');
select set_config('test.progress_r',(select id::text from public.rules where challenge_id=current_setting('test.progress_c')::uuid and label='Marche'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.progress_c')::uuid);
select public.create_team(current_setting('test.progress_c')::uuid,'Progress équipe');
select set_config('test.progress_code',(select invite_code from public.my_team(current_setting('test.progress_c')::uuid)),true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.progress_c')::uuid,auth.uid(),current_setting('test.progress_r')::uuid,current_setting('test.progress_start')::date+d,4 from (values(0),(0),(1),(2),(3),(4),(5),(7),(8),(9)) v(d);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.progress_c')::uuid);
select public.join_team(current_setting('test.progress_c')::uuid,current_setting('test.progress_code'));
do $$declare c uuid:=current_setting('test.progress_c')::uuid;j jsonb;begin
 j:=public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 35::numeric then raise exception 'Personal bonuses wrong: %',j;end if;
 j:=public.my_team_details(c,current_setting('test.progress_start')::date)->'bonus_progress';
 if jsonb_array_length(j)<>1 or jsonb_array_length(j->0->'members')<>2 then raise exception 'Expected one visible objective and two members: %',j;end if;
 if not exists(select 1 from jsonb_array_elements(j->0->'members') m where m->>'id'=auth.uid()::text and (m->>'points')::numeric=0 and not (m->>'earned')::boolean) then raise exception 'Inactive teammate omitted or incorrectly rewarded';end if;
 begin perform public.admin_set_team_bonus_progress(c,current_setting('test.progress_b')::uuid,false);raise exception 'Nonadmin visibility toggle' using errcode='P0002';exception when raise_exception then null;end;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.progress_c')::uuid,auth.uid(),current_setting('test.progress_r')::uuid,current_setting('test.progress_start')::date+d,4 from (values(4),(9)) v(d);
do $$declare c uuid:=current_setting('test.progress_c')::uuid;j jsonb;other jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 other:=public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 40::numeric or (other->>'bonus_total')::numeric is distinct from 75::numeric then raise exception 'Team awards wrong: %, %',j,other;end if;
 if (select jsonb_array_length(r->'earned_team_rows') from jsonb_array_elements(public.automatic_bonus_rules(c)) r where r->>'id'=current_setting('test.progress_b')) is distinct from 2 then raise exception 'Own team rows missing';end if;
 if (select jsonb_array_length(r->'earned_team_rows') from jsonb_array_elements(public.automatic_bonus_rules(c)) r where r->>'title'='Hidden') is distinct from 0 then raise exception 'Ineligible hidden bonus awarded';end if;
 if (select count(*) from jsonb_array_elements(other->'bonus_rows') r where r->>'label'='Streak')<>3 then raise exception 'Streak blocks wrong';end if;
 if (select count(*) from jsonb_array_elements(other->'bonus_rows') r where r->>'label'='Weekly')<>2 then raise exception 'Weekly days wrong';end if;
 j:=public.my_team_details(c,current_setting('test.progress_start')::date)->'bonus_progress';
 if (select count(*) from jsonb_array_elements(j->0->'members') m where (m->>'points')::numeric>=1 and (m->>'earned')::boolean)<>2 then raise exception 'Completion mismatch: %',j;end if;
 if (select (m->>'points')::numeric from jsonb_array_elements(j->0->'members') m where m->>'id'=auth.uid()::text)<>2 then raise exception 'Sports points mismatch: %',j;end if;
end$$;
delete from public.activities where challenge_id=current_setting('test.progress_c')::uuid and user_id=auth.uid();
do $$begin
 if (public.participant_profile(current_setting('test.progress_c')::uuid,auth.uid(),current_date,0)->>'bonus_total')::numeric<>0 then raise exception 'Team award not removed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin if public.my_team_details(current_setting('test.progress_c')::uuid,current_date) is not null then raise exception 'Other team data exposed';end if;end$$;
select public.admin_set_team_bonus_progress(current_setting('test.progress_c')::uuid,current_setting('test.progress_b')::uuid,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin if public.my_team_details(current_setting('test.progress_c')::uuid,current_setting('test.progress_start')::date)->'bonus_progress' is distinct from '[]'::jsonb then raise exception 'Hidden progress still shown';end if;end$$;
rollback;
