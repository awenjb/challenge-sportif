begin;
-- Isolated closed event: two full weeks, with one sport cap and repeated activity.
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview)
values('10000000-0000-0000-0000-000000000974','Bilan CI',date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-14,date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-1,'published','private',false,false);
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order)
values('20000000-0000-0000-0000-000000000974','10000000-0000-0000-0000-000000000974','Course','km',1,10,0,1),('20000000-0000-0000-0000-000000000975','10000000-0000-0000-0000-000000000974','Vélo','km',2,null,0,2);
insert into public.memberships(challenge_id,user_id) values('10000000-0000-0000-0000-000000000974','00000000-0000-0000-0000-000000000002');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select c.id,'00000000-0000-0000-0000-000000000002',v.rule_id::uuid,c.starts_on+v.day,v.quantity
from public.challenges c cross join (values ('20000000-0000-0000-0000-000000000974',0,4),('20000000-0000-0000-0000-000000000974',7,8),('20000000-0000-0000-0000-000000000974',8,8),('20000000-0000-0000-0000-000000000975',8,6)) v(rule_id,day,quantity)
where c.id='10000000-0000-0000-0000-000000000974';
insert into public.event_successes(id,challenge_id,title,scope,criterion,threshold,starts_on,ends_on,frequency)
select '50000000-0000-0000-0000-000000000976',id,'Deux activités CI','personal','activity_count',2,starts_on,ends_on,'once' from public.challenges where id='10000000-0000-0000-0000-000000000974';
insert into public.bonus_events(id,challenge_id,title,points,starts_on,ends_on)
select '60000000-0000-0000-0000-000000000974',id,'Bonus CI',5,starts_on+9,starts_on+9 from public.challenges where id='10000000-0000-0000-0000-000000000974';
insert into public.bonus_claims(event_id,challenge_id,user_id,activity_date,points)
select b.id,b.challenge_id,'00000000-0000-0000-0000-000000000002',b.starts_on,b.points from public.bonus_events b where b.id='60000000-0000-0000-0000-000000000974';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('private');
do $$declare c uuid:='10000000-0000-0000-0000-000000000974'; wk date:=date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-7; j jsonb;b jsonb;begin
 j:=public.my_sport_recap(c,wk+2);
 b:=public.ranking_bundle(c,wk);
 if j is null or (j->>'points')::numeric is distinct from 18::numeric or (j->>'sport_points')::numeric is distinct from 13::numeric or (j->>'bonus_points')::numeric is distinct from 5::numeric or (j->>'previous_points')::numeric is distinct from 4::numeric or j->>'activities' is distinct from '3' or j->>'active_days' is distinct from '2' or j->>'sports_count' is distinct from '2' or j->>'success_count' is distinct from '1' or j->'rank' is distinct from b->'individual'->0->'weekly_rank' then raise exception 'Weekly recap mismatch %',j;end if;
 j:=public.my_sport_recap(c,null);
 if j is null or (j->>'points')::numeric is distinct from 22::numeric or j->>'activities' is distinct from '4' or j->>'active_days' is distinct from '3' or j->>'elapsed_days' is distinct from '14' or (j->'best_week'->>'points')::numeric is distinct from 18::numeric or j->'event_totals'->>'active_participants' is distinct from '1' or j->'rank' is distinct from b->'individual'->0->'total_rank' then raise exception 'Final recap mismatch %',j;end if;
 if public.my_sport_recap(c,wk+7) is not null then raise exception 'Out of range week returned';end if;
 if public.my_sport_recap('10000000-0000-0000-0000-000000000001',null) is not null then raise exception 'Active event final recap returned';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.my_sport_recap('10000000-0000-0000-0000-000000000974',null) is not null then raise exception 'Nonmember private recap exposed';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.my_sport_recap('10000000-0000-0000-0000-000000000974',null);raise exception 'Anonymous recap permitted' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
