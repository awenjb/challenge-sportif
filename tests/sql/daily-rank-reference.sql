begin;
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000981','Référence quotidienne CI',current_date-20,current_date+7,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,sort_order) values('20000000-0000-0000-0000-000000000981','10000000-0000-0000-0000-000000000981','Course','km',1,1);
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000981','10000000-0000-0000-0000-000000000981','Équipe A','rankrefa'),('30000000-0000-0000-0000-000000000982','10000000-0000-0000-0000-000000000981','Équipe B','rankrefb');
insert into public.memberships(challenge_id,user_id,team_id) values ('10000000-0000-0000-0000-000000000981','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000981'),('10000000-0000-0000-0000-000000000981','00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000982');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000981','00000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000981',(now() at time zone 'America/Toronto')::date-1,10);
-- Simulate a fresh day, with no ranking page viewed before the first write.
delete from event_private.daily_rank_reference where challenge_id='10000000-0000-0000-0000-000000000981';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000981',auth.uid(),'20000000-0000-0000-0000-000000000981',(now() at time zone 'America/Toronto')::date-1,20);
do $$declare c uuid:='10000000-0000-0000-0000-000000000981';d date:=(now() at time zone 'America/Toronto')::date; j jsonb;r jsonb;begin
 j:=public.my_dashboard_summary(c,d);r:=public.ranking_bundle(c,d);
 if j->>'rank' is distinct from '1' or j->>'rank_change' is distinct from '1' or j->'team'->>'rank_change' is distinct from '1' then raise exception 'Retroactive rank change missing %',j;end if;
 if r->'individual'->0->>'rank_change' is distinct from '1' or r->'individual'->1->>'rank_change' is distinct from '-1' or r->'teams'->0->>'rank_change' is distinct from '1' then raise exception 'Leaderboard baseline mismatch %',r;end if;
 if j->>'daily_points' is distinct from '0' then raise exception 'Activity date points changed %',j;end if;
 if exists(select 1 from jsonb_array_elements(public.ranking_bundle(c,d-7)->'individual') x where x->>'weekly_rank_change' is not null) then raise exception 'Historical weekly movement';end if;
end$$;
reset role;
do $$begin
 if (select count(*) from event_private.daily_rank_reference where challenge_id='10000000-0000-0000-0000-000000000981')<>1 then raise exception 'Duplicate snapshot';end if;
end$$;
update event_private.daily_rank_reference set reference_date=reference_date-1 where challenge_id='10000000-0000-0000-0000-000000000981';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000981';d date:=(now() at time zone 'America/Toronto')::date;begin
 if public.my_dashboard_summary(c,d)->>'rank_change' is distinct from '0' then raise exception 'New day did not reset reference';end if;
end$$;
reset role;
rollback;
