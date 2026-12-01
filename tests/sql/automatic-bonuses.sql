begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Automatique CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_status(current_setting('test.edition')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Marche'),true);
select set_config('test.bonus',public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Marche quotidienne',current_setting('test.rule')::uuid,3,5,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily')::text,true);
select public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Une fois',null,0,10,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once');
select public.admin_create_automatic_bonus(current_setting('test.edition')::uuid,'Jour exclu',null,0,99,current_date-14,current_date+7,array[((extract(isodow from (now() at time zone 'America/Toronto')::date)::int+2)%7+1)]::smallint[],'daily');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Auto CI');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date+v.d,v.q from (values (0,1),(0,2),(-1,4)) v(d,q);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 20::numeric or jsonb_array_length(j->'bonus_rows')<>3 then raise exception 'Automatic bonus mismatch: %',j;end if;
 if (j->>'points')::numeric is distinct from ((j->>'sport_total')::numeric+20) then raise exception 'Score mismatch';end if;
 if (select activity_count from public.leaderboard_details(c,current_date,false) where id=auth.uid())<>3 then raise exception 'Automatic bonus counted as an activity';end if;
 if not exists(select 1 from jsonb_array_elements(public.my_team_timeline(c)->'members') m where m->>'id'=auth.uid()::text and (m->'points'->-1->>'points')::numeric=(j->>'points')::numeric) then raise exception 'Timeline mismatch';end if;
 begin perform public.admin_set_automatic_bonus_enabled(current_setting('test.bonus')::uuid,false);raise exception 'Non-admin could disable' using errcode='P0002';exception when raise_exception then null;end;
end$$;
delete from public.activities where challenge_id=current_setting('test.edition')::uuid and quantity=2;
do $$begin
 if (public.participant_profile(current_setting('test.edition')::uuid,auth.uid(),current_date,0)->>'bonus_total')::numeric is distinct from 15::numeric then raise exception 'Bonus not recalculated';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_automatic_bonus_enabled(current_setting('test.bonus')::uuid,false);
do $$begin
 if (public.participant_profile(current_setting('test.edition')::uuid,'00000000-0000-0000-0000-000000000002',current_date,0)->>'bonus_total')::numeric is distinct from 10::numeric then raise exception 'Disable did not recalculate';end if;
end$$;
rollback;
