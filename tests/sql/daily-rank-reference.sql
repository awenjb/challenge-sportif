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
 if (j->>'daily_points')::numeric is distinct from 0::numeric then raise exception 'Activity date points changed %',j;end if;
 if exists(select 1 from jsonb_array_elements(public.ranking_bundle(c,d-7)->'individual') x where x->>'weekly_rank_change' is not null) then raise exception 'Historical weekly movement';end if;
 if extract(isodow from d)>1 and r->'individual'->0->>'weekly_rank_change' is distinct from '1' then raise exception 'Weekly retroactive rank movement missing %',r;end if;
 begin perform * from event_private.daily_rank_reference;raise exception 'Reference exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
-- Edits and deletions must change the live position, never the baseline.
update public.activities set quantity=5 where challenge_id='10000000-0000-0000-0000-000000000981' and user_id=auth.uid();
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary('10000000-0000-0000-0000-000000000981',current_date);
 if j->>'rank' is distinct from '2' or j->>'rank_change' is distinct from '0' then raise exception 'Edited activity changed reference %',j;end if;
end$$;
delete from public.activities where challenge_id='10000000-0000-0000-0000-000000000981' and user_id=auth.uid();
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary('10000000-0000-0000-0000-000000000981',current_date);
 if j->>'rank' is distinct from '2' or j->>'rank_change' is distinct from '0' then raise exception 'Deleted activity changed reference %',j;end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000981',auth.uid(),'20000000-0000-0000-0000-000000000981',(now() at time zone 'America/Toronto')::date-1,20);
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
-- Closed editions never show a daily variation, even with a stored baseline.
update public.challenges set status='closed' where id='10000000-0000-0000-0000-000000000981';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000981';begin
 if public.my_dashboard_summary(c,current_date)->>'rank_change' is not null then raise exception 'Closed event movement shown';end if;
end$$;
reset role;
rollback;
