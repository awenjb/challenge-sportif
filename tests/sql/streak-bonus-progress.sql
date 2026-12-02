begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.progress_start',(date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-14)::text,true);
select set_config('test.progress_c',public.admin_create_edition('Streak progress CI',current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'')::text,true);
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Weekly','weekly_days',3,10,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily');
select set_config('test.streak_id',public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Streak','streak',3,5,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily',false,true)::text,true);
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Hidden streak','streak',100,5,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily');
select public.admin_create_progress_bonus(current_setting('test.progress_c')::uuid,'Team','team_points',1,20,current_setting('test.progress_start')::date,current_setting('test.progress_start')::date+20,'daily');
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
 if jsonb_array_length(j->'statistics'->'streak_bonuses')<>1 or (j->'statistics'->'streak_bonuses'->0->>'earned_count')::int<>3 then raise exception 'Streak progress mismatch: %',j;end if;
 if public.participant_profile(c,auth.uid(),current_date,50)->'statistics' is distinct from 'null'::jsonb then raise exception 'Progress repeated on later page';end if;
 begin perform public.admin_set_profile_bonus_progress(c,current_setting('test.streak_id')::uuid,false);raise exception 'Nonadmin toggle' using errcode='P0002';exception when raise_exception then null;end;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.progress_c')::uuid,auth.uid(),current_setting('test.progress_r')::uuid,current_setting('test.progress_start')::date+d,4 from (values(4),(9)) v(d);
do $$declare c uuid:=current_setting('test.progress_c')::uuid;j jsonb;other jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 other:=public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 40::numeric or (other->>'bonus_total')::numeric is distinct from 75::numeric then raise exception 'Team awards wrong: %, %',j,other;end if;
 if (select jsonb_array_length(r->'earned_team_rows') from jsonb_array_elements(public.automatic_bonus_rules(c)) r where r->>'criterion'='team_points')<>2 then raise exception 'Own team rows missing';end if;
 if (select count(*) from jsonb_array_elements(other->'bonus_rows') r where r->>'label'='Streak')<>3 then raise exception 'Streak blocks wrong';end if;
 if (select count(*) from jsonb_array_elements(other->'bonus_rows') r where r->>'label'='Weekly')<>2 then raise exception 'Weekly days wrong';end if;
end$$;
delete from public.activities where challenge_id=current_setting('test.progress_c')::uuid and user_id=auth.uid();
do $$begin
 if (public.participant_profile(current_setting('test.progress_c')::uuid,auth.uid(),current_date,0)->>'bonus_total')::numeric<>0 then raise exception 'Team award not removed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_profile_bonus_progress(current_setting('test.progress_c')::uuid,current_setting('test.streak_id')::uuid,false);
do $$begin if public.participant_profile(current_setting('test.progress_c')::uuid,'00000000-0000-0000-0000-000000000002',current_date,0)->'statistics'->'streak_bonuses' is distinct from '[]'::jsonb then raise exception 'Hidden streak exposed';end if;end$$;
rollback;
