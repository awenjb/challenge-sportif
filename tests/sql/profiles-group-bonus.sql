begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.group',public.admin_create_edition('Bonus CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.group')::uuid,10,1);
select public.admin_set_status(current_setting('test.group')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.group')::uuid and label='Vélo'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.group')::uuid);
select public.create_team(current_setting('test.group')::uuid,'Groupe CI');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.group')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.group')::uuid);
do $$begin
 if public.participant_profile(current_setting('test.group')::uuid,'00000000-0000-0000-0000-000000000002',current_date,0) is not null then raise exception 'Profile leaked to unrelated participant';end if;
end$$;
select public.join_team(current_setting('test.group')::uuid,current_setting('test.code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.group')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,30,array['00000000-0000-0000-0000-000000000002'::uuid] from generate_series(1,2);
do $$declare c uuid:=current_setting('test.group')::uuid; j jsonb;begin
 if (select points from public.leaderboard(c,current_date,false) where name='Coureur') is distinct from 30::numeric then raise exception 'Weekly bonus wrong';end if;
 if (select points from public.leaderboard(c,current_date,true) where name='Groupe CI') is distinct from 30::numeric then raise exception 'Team bonus wrong';end if;
 j:=public.my_team_timeline(c);
 if not exists(select 1 from jsonb_array_elements(j->'members') m where m->>'id'=auth.uid()::text and (m->'points'->0->>'points')::numeric=30) then raise exception 'Timeline bonus wrong';end if;
 if public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0) is null then raise exception 'Teammate profile missing';end if;
 begin
 insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids) values(c,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,30,array[auth.uid()]);
 raise exception 'Self accepted' using errcode='P0002';exception when raise_exception then null;end;
end$$;
rollback;
