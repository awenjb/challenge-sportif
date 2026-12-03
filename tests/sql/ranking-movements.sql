begin;
-- Current team and another team, a new collective bonus flips the ranking today.
insert into public.teams(id,challenge_id,name,invite_code,emblem) values('30000000-0000-0000-0000-000000000981','10000000-0000-0000-0000-000000000001','Équipe concurrente','rank981','flame:ruby');
insert into public.memberships(challenge_id,user_id,team_id) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000981');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date-1,90);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_collective_bonus('10000000-0000-0000-0000-000000000001',null,'Bonus classement','','team_size',null,2,50,(now() at time zone 'America/Toronto')::date,(now() at time zone 'America/Toronto')::date,array[1,2,3,4,5,6,7]::smallint[],'once',true,'all',2);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; d date:=(now() at time zone 'America/Toronto')::date;j jsonb;t jsonb;r jsonb;begin
 j:=public.ranking_bundle(c,d);
 t:=j->'teams'->0;
 if (t->>'points')::numeric<>70 or (t->>'total_rank')::int<>1 or (t->>'rank_change')::int<>1 then raise exception 'Team ranking movement mismatch %',j;end if;
 if j->'teams'->1->>'emblem'<>'flame:ruby' then raise exception 'Team emblem missing';end if;
 if (select sum((x->>'points')::numeric) from jsonb_array_elements(j->'individual') x)<>50 then raise exception 'Individual points changed';end if;
 if (t->>'rank_change')::int is distinct from (public.my_dashboard_summary(c,d)->'team'->>'rank_change')::int then raise exception 'Dashboard and leaderboard disagree';end if;
 if extract(isodow from d)>1 and ((t->>'weekly_rank_change')::int is distinct from 1) then raise exception 'Weekly movement mismatch';end if;
 if extract(isodow from d)=1 and t->>'weekly_rank_change' is not null then raise exception 'Monday comparison fabricated';end if;
 r:=public.ranking_bundle(c,d-7);
 if exists(select 1 from jsonb_array_elements(r->'teams') x where x->>'weekly_rank_change' is not null) then raise exception 'Historical weekly movement should not be shown';end if;
end$$;
rollback;
