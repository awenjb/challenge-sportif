begin;
reset role;
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values
 ('20000000-0000-0000-0000-000000000099','10000000-0000-0000-0000-000000000001','Marche','km',1,10,0,99);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000099',(now() at time zone 'America/Toronto')::date,100);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if j->'favorite_activity'->>'label' is distinct from 'Vélo' or (j->'favorite_activity'->>'points')::numeric is distinct from 20::numeric then raise exception 'Favorite ignores actual capped points: %',j;end if;
 if (public.participant_profile(c,auth.uid(),current_date-7,50)->'favorite_activity') is distinct from j->'favorite_activity' then raise exception 'Favorite depends on pagination or week';end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select '10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000099',(now() at time zone 'America/Toronto')::date-d,10 from (values(7),(14)) v(d);
do $$begin
 if public.participant_profile('10000000-0000-0000-0000-000000000001',auth.uid(),current_date,0)->'favorite_activity'->>'label' is distinct from 'Marche' then raise exception 'Favorite did not update across weeks';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if public.participant_profile(c,auth.uid(),current_date,0)->'favorite_activity' is distinct from 'null'::jsonb then raise exception 'Empty favorite incorrect';end if;
 if public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0)->'favorite_activity'->>'label' is distinct from 'Marche' then raise exception 'Other participant favorite incorrect';end if;
end$$;
rollback;
