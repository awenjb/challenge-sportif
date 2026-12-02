begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Succès récents CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.edition')::uuid,10,1);
select set_config('test.event',public.admin_create_bonus(current_setting('test.edition')::uuid,'Sortie spéciale','',15,current_date-1,current_date+1)::text,true);
select set_config('test.token',(select e->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.edition')::uuid)) e where e->>'id'=current_setting('test.event')),true);
select public.admin_create_progress_bonus(current_setting('test.edition')::uuid,'Jour actif','weekly_days',1,5,current_date-14,current_date+7,'daily');
select public.admin_create_progress_bonus(current_setting('test.edition')::uuid,'Collectif','team_points',1,7,current_date-14,current_date+7,'daily');
select public.admin_set_status(current_setting('test.edition')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Vélo'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Succès équipe');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.edition')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.join_team(current_setting('test.edition')::uuid,current_setting('test.code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,30,array['00000000-0000-0000-0000-000000000002'::uuid] from generate_series(1,2);
select public.claim_bonus(current_setting('test.token')::uuid);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;p jsonb;expected jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 p:=public.participant_profile(c,auth.uid(),current_date,0);
 if jsonb_array_length(j->'recent_successes')<>3 or (j->>'bonus_total')::numeric is distinct from 30 then raise exception 'Recent successes wrong: %',j;end if;
 select jsonb_agg(value order by ord) into expected from jsonb_array_elements(p->'bonus_rows') with ordinality as x(value,ord) where ord<=3;
 if j->'recent_successes' is distinct from expected then raise exception 'Profile and dashboard bonuses differ: % vs %',j,expected;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 if j->'recent_successes' is distinct from '[]'::jsonb or (j->>'bonus_total')::numeric is distinct from 0 then raise exception 'Other member bonus leaked: %',j;end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values(current_setting('test.edition')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,30);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:=current_setting('test.edition')::uuid;j jsonb;p jsonb;expected jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 p:=public.participant_profile(c,auth.uid(),current_date,0);
 if jsonb_array_length(p->'bonus_rows')<>4 or jsonb_array_length(j->'recent_successes')<>3 or (j->>'bonus_total')::numeric is distinct from 37 then raise exception 'Team success or limit wrong: %',j;end if;
 select jsonb_agg(value order by ord) into expected from jsonb_array_elements(p->'bonus_rows') with ordinality as x(value,ord) where ord<=3;
 if j->'recent_successes' is distinct from expected then raise exception 'Recent order mismatch';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 if public.my_dashboard_summary(current_setting('test.edition')::uuid,current_date) is not null then raise exception 'Nonmember dashboard allowed';end if;
end$$;
rollback;
