begin;
-- A fresh team with no activities can earn a size award.
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000956','Taille équipe',(now() at time zone 'America/Toronto')::date-7,(now() at time zone 'America/Toronto')::date+7,'published');
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000956','10000000-0000-0000-0000-000000000956','Équipe taille','team956');
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000956','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000956');
select set_config('test.size_c','10000000-0000-0000-0000-000000000956',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_success(current_setting('test.size_c')::uuid,null,'Le duo','','team','team_size',null,2,(now() at time zone 'America/Toronto')::date-7,(now() at time zone 'America/Toronto')::date+7,array[1,2,3,4,5,6,7]::smallint[],'once','team');
select public.admin_save_collective_bonus(current_setting('test.size_c')::uuid,null,'Bonus duo','','team_size',null,2,50,(now() at time zone 'America/Toronto')::date-7,(now() at time zone 'America/Toronto')::date+7,array[1,2,3,4,5,6,7]::smallint[],'once',true,'all',2);
do $$begin
 begin perform public.admin_save_success(current_setting('test.size_c')::uuid,null,'Invalide','','personal','team_size',null,2,current_date,current_date,array[1,2,3,4,5,6,7]::smallint[],'once','team');raise exception 'Personal size accepted' using errcode='P0002';exception when check_violation then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.my_team_details(current_setting('test.size_c')::uuid,(now() at time zone 'America/Toronto')::date);
 if (j->>'collective_bonus_points')::numeric<>0 or jsonb_array_length(j->'honors')<>0 or (j->'collective_bonuses'->0->>'team_size')::int<>1 then raise exception 'Premature size award: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.size_c')::uuid);
select public.join_team(current_setting('test.size_c')::uuid,'team956');
do $$declare c uuid:=current_setting('test.size_c')::uuid;d date:=(now() at time zone 'America/Toronto')::date;j jsonb;begin
 j:=public.my_team_details(c,d);
 if (j->>'collective_bonus_points')::numeric<>50 or (j->>'points')::numeric<>50 or (j->>'activity_count')::int<>0 or jsonb_array_length(j->'honors')<>1 then raise exception 'Size award missing: %',j;end if;
 if (j->'collective_bonuses'->0->>'earned_on')::date<>d or (j->'honors'->0->>'activity_date')::date<>d then raise exception 'Wrong join date';end if;
 if (public.participant_profile(c,auth.uid(),d,0)->>'points')::numeric<>0 then raise exception 'Personal score changed';end if;
 if (public.ranking_bundle(c,d)->'teams'->0->>'points')::numeric<>50 then raise exception 'Team ranking changed incorrectly';end if;
end$$;
reset role;
update public.memberships set team_id=null where challenge_id=current_setting('test.size_c')::uuid and user_id='00000000-0000-0000-0000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.my_team_details(current_setting('test.size_c')::uuid,(now() at time zone 'America/Toronto')::date);
 if (j->>'collective_bonus_points')::numeric<>0 or jsonb_array_length(j->'honors')<>0 then raise exception 'Size award not recalculated';end if;
end$$;
rollback;
