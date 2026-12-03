begin;
-- Isolated fixture uses the existing historical event and two current members.
select set_config('test.collective_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.collective_t','30000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.collective_b',public.admin_save_collective_bonus(current_setting('test.collective_c')::uuid,null,'Tous en mouvement','','activity_count',null,1,100,(now() at time zone 'America/Toronto')::date,(now() at time zone 'America/Toronto')::date,array[1,2,3,4,5,6,7]::smallint[],'weekly',true)::text,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.collective_c')::uuid;j jsonb;begin
 j:=public.my_team_details(c,current_date);
 if (j->>'collective_bonus_points')::numeric<>0 or (j->>'points')::numeric<>20 then raise exception 'Solo team awarded collective points: %',j;end if;
 if jsonb_array_length(j->'collective_bonuses')<>1 then raise exception 'Missing visible card';end if;
 begin perform public.admin_collective_bonuses(c);raise exception 'Non-admin read' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.collective_bonus_evaluation(c,null);raise exception 'Internal evaluator exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.collective_c')::uuid);
select public.join_team(current_setting('test.collective_c')::uuid,'team1');
do $$declare j jsonb;begin
 j:=public.my_team_details(current_setting('test.collective_c')::uuid,current_date);
 if (j->>'collective_bonus_points')::numeric<>0 or jsonb_array_length(j->'collective_bonuses'->0->'members')<>2 then raise exception 'Missing zero progress member: %',j;end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.collective_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,30);
do $$declare c uuid:=current_setting('test.collective_c')::uuid; d date:=(now() at time zone 'America/Toronto')::date;j jsonb;r jsonb;begin
 j:=public.my_team_details(c,d);r:=public.ranking_bundle(c,d);
 if (j->>'collective_bonus_points')::numeric<>100 or (j->>'collective_weekly_points')::numeric<>100 or (j->>'points')::numeric<>130 then raise exception 'Collective totals mismatch: %',j;end if;
 if (select sum((m->>'points')::numeric) from jsonb_array_elements(r->'individual') m)<>30 or (r->'teams'->0->>'points')::numeric<>130 then raise exception 'Ranking mismatch: %',r;end if;
 if (public.my_dashboard_summary(c,d)->'team'->>'points')::numeric<>130 then raise exception 'Dashboard mismatch';end if;
 if (select points from public.leaderboard(c,d,true) limit 1)<>130 then raise exception 'Legacy ranking mismatch';end if;
 if (select sum((w->>'sport_points')::numeric+(w->>'bonus_points')::numeric) from jsonb_array_elements(j->'weekly_totals') w)<>130 then raise exception 'Weekly chart mismatch';end if;
 if (j->'collective_bonuses'->0->>'earned_on')::date<>d then raise exception 'Award date mismatch';end if;
 if (public.participant_profile(c,auth.uid(),d,0)->>'points')::numeric<>10 then raise exception 'Individual profile changed';end if;
end$$;
reset role;
update public.challenges set team_scoring='average' where id=current_setting('test.collective_c')::uuid;
set local role authenticated;
do $$declare c uuid:=current_setting('test.collective_c')::uuid;d date:=(now() at time zone 'America/Toronto')::date;begin
 if (public.my_team_details(c,d)->>'points')::numeric<>115 or (public.ranking_bundle(c,d)->'teams'->0->>'points')::numeric<>115 then raise exception 'Average mode mismatch';end if;
end$$;
delete from public.activities where challenge_id=current_setting('test.collective_c')::uuid and user_id=auth.uid();
do $$begin if (public.my_team_details(current_setting('test.collective_c')::uuid,current_date)->>'collective_bonus_points')::numeric<>0 then raise exception 'Award not recalculated after deletion';end if;end$$;
rollback;
