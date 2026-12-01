begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Profil bonus CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.edition')::uuid,10,1);
select set_config('test.event',public.admin_create_bonus(current_setting('test.edition')::uuid,'Sortie spéciale','',15,current_date-1,current_date+1)::text,true);
select set_config('test.token',(select e->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.edition')::uuid)) e where e->>'id'=current_setting('test.event')),true);
select public.admin_set_status(current_setting('test.edition')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Vélo'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Profil bonus équipe');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.edition')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.join_team(current_setting('test.edition')::uuid,current_setting('test.code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,30,array['00000000-0000-0000-0000-000000000002'::uuid] from generate_series(1,2);
select public.claim_bonus(current_setting('test.token')::uuid);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'total')::int<>2 or jsonb_array_length(j->'rows')<>2 or jsonb_array_length(j->'bonus_rows')<>2 or (j->>'bonus_total')::numeric<>25 or (j->>'points')::numeric<>45 then raise exception 'Profile bonus breakdown incorrect: %',j;end if;
 if (select sum((b->>'points')::numeric) from jsonb_array_elements(j->'bonus_rows') b where b->>'kind'='group') is distinct from 10::numeric then raise exception 'Group bonus duplicated';end if;
 j:=public.participant_profile(c,auth.uid(),current_date,50);
 if jsonb_array_length(j->'rows')<>0 or jsonb_array_length(j->'bonus_rows')<>2 then raise exception 'Bonus history truncated by sport pagination';end if;
 if (select activity_count from public.leaderboard_details(c,current_date,false) where id=auth.uid())<>3 then raise exception 'Ranking count changed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.edition')::uuid,'00000000-0000-0000-0000-000000000003',current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 25::numeric then raise exception 'Other profile bonus missing';end if;
 j:=public.participant_profile(current_setting('test.edition')::uuid,auth.uid(),current_date,0);
 if (j->>'bonus_total')::numeric is distinct from 0::numeric or jsonb_array_length(j->'bonus_rows')<>0 then raise exception 'Bonus credited to wrong participant';end if;
end$$;
rollback;
