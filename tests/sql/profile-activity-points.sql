begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
-- Fixture already has 60 km (20 points); next entries reach and exceed the 300 km cap.
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('50000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,240),
 ('50000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,30);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'sport_total')::numeric is distinct from 100::numeric or (j->>'points')::numeric is distinct from 100::numeric then raise exception 'Sport total mismatch: %',j;end if;
 if (select (a->>'points')::numeric from jsonb_array_elements(j->'rows') a where a->>'id'='50000000-0000-0000-0000-000000000001') is distinct from 80::numeric then raise exception 'Increment to threshold wrong';end if;
 if (select (a->>'points')::numeric from jsonb_array_elements(j->'rows') a where a->>'id'='50000000-0000-0000-0000-000000000002') is distinct from 0::numeric then raise exception 'Excess points wrong';end if;
end$$;
-- Verify cumulative scoring is calculated before page slicing.
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
 select '10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,3 from generate_series(1,51);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;k jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0); k:=public.participant_profile(c,auth.uid(),current_date,50);
 if jsonb_array_length(j->'rows')<>50 or jsonb_array_length(k->'rows')<>4 then raise exception 'Pagination mismatch';end if;
 if (select sum((a->>'points')::numeric) from jsonb_array_elements((j->'rows')||(k->'rows')) a) is distinct from (j->>'sport_total')::numeric then raise exception 'Paginated scores do not sum';end if;
end$$;
-- Configure fractional points, a second tier, rounding and a cap as database owner in this rolled-back test.
reset role;
update public.rules set units_per_point=7,full_rate_limit=30,excess_rate=0.5,second_rate_limit=60,final_rate=0.25,weekly_points_cap=8,rounding='nearest' where id='20000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;k jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0); k:=public.participant_profile(c,auth.uid(),current_date,50);
 if (j->>'sport_total')::numeric is distinct from 8::numeric or (j->>'points')::numeric is distinct from 8::numeric then raise exception 'Advanced rule cap mismatch';end if;
 if (select sum((a->>'points')::numeric) from jsonb_array_elements((j->'rows')||(k->'rows')) a) is distinct from 8::numeric then raise exception 'Advanced rule increments mismatch';end if;
end$$;
rollback;
