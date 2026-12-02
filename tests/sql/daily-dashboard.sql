begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; d date:=(now() at time zone 'America/Toronto')::date; j jsonb;begin
 j:=public.my_dashboard_summary(c,d);
 if (j->>'points')::numeric is distinct from 20 or (j->>'daily_points')::numeric is distinct from 20 or (j->>'rank')::int is distinct from 1 or (j->>'participant_count')::int is distinct from 1 then raise exception 'Daily dashboard mismatch: %',j;end if;
 if (j->'team'->>'daily_points')::numeric is distinct from 20 then raise exception 'Team daily points mismatch';end if;
 insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(c,auth.uid(),'20000000-0000-0000-0000-000000000001',d-1,300);
 j:=public.my_dashboard_summary(c,d);
 if (j->>'points')::numeric is distinct from (select (x->>'points')::numeric from jsonb_array_elements(public.ranking_bundle(c,d)->'individual') x where x->>'id'=auth.uid()::text) then raise exception 'Ranking total mismatch';end if;
 if (j->>'daily_points')::numeric is distinct from (case when extract(isodow from d)=1 then 20 else 0 end)::numeric then raise exception 'Daily cap mismatch: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.my_dashboard_summary('10000000-0000-0000-0000-000000000001',current_date) is not null then raise exception 'Nonmember dashboard access';end if;
end$$;
rollback;
