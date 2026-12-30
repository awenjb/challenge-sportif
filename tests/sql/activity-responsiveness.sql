-- Test the final schema, with the quota bonus enabled, as a real participant.
begin;
do $$begin if public.release_schema_version()<>88 then raise exception 'Schema version incorrect';end if;end$$;
insert into public.challenges(id,name,starts_on,ends_on,status)
values('10000000-0000-0000-0000-000000000988','Réactivité CI',(now() at time zone 'America/Toronto')::date-14,(now() at time zone 'America/Toronto')::date+7,'draft');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order)
values
 ('20000000-0000-0000-0000-000000000988','10000000-0000-0000-0000-000000000988','Marche','km',1,30,0,1),
 ('20000000-0000-0000-0000-000000000989','10000000-0000-0000-0000-000000000988','Course','km',1,null,0,2);
insert into public.memberships(challenge_id,user_id) values
 ('10000000-0000-0000-0000-000000000988','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000988','00000000-0000-0000-0000-000000000003');
insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
values('10000000-0000-0000-0000-000000000988','Quota atteint','weekly_quotas',1,5,(now() at time zone 'America/Toronto')::date-14,(now() at time zone 'America/Toronto')::date+7,'daily');
update public.challenges set status='published' where id='10000000-0000-0000-0000-000000000988';

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select set_config('test.responsive_day',(now() at time zone 'America/Toronto')::date::text,true);
select set_config('test.responsive_challenge','10000000-0000-0000-0000-000000000988',true);

-- Rank reads before the first declaration do not establish or lock the daily reference.
select public.ranking_bundle(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
reset role;
do $$begin
 if exists(select 1 from event_private.daily_rank_reference where challenge_id=current_setting('test.responsive_challenge')::uuid) then raise exception 'Ranking read created the daily write reference';end if;
end$$;
set local role authenticated;
-- First 20km.
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity)
values('40000000-0000-0000-0000-000000000988',current_setting('test.responsive_challenge')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000988',current_setting('test.responsive_day')::date,20);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
 if (j->>'points')::numeric is distinct from 20 or (j->>'quota_count')::int is distinct from 0 then raise exception 'First walk incorrect: %',j;end if;
end$$;
-- Second 20km crosses the 30km quota: 30 sport points + 5 quota bonus.
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity)
values('40000000-0000-0000-0000-000000000989',current_setting('test.responsive_challenge')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000988',current_setting('test.responsive_day')::date,20);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
 if (j->>'points')::numeric is distinct from 35 or (j->>'quota_count')::int is distinct from 1 then raise exception 'Second walk incorrect: %',j;end if;
end$$;
-- A third activity must still be accepted; the ranking must use the new revision immediately.
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity)
values('40000000-0000-0000-0000-000000000990',current_setting('test.responsive_challenge')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000989',current_setting('test.responsive_day')::date,5);
do $$declare j jsonb;r jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
 select x into r from jsonb_array_elements(public.ranking_bundle(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date)->'individual') x where x->>'id'=auth.uid()::text;
 if (j->>'points')::numeric is distinct from 40 or (r->>'points')::numeric is distinct from 40 or (r->>'quota_count')::int is distinct from 1 or (r->>'activity_count')::int is distinct from 3 then raise exception 'Third write or rank stale: % %',j,r;end if;
end$$;
-- Historical ranking uses a different cache entry; no eviction of current week.
select public.ranking_bundle(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date-7);
reset role;
do $$declare c uuid:=current_setting('test.responsive_challenge')::uuid;begin
 if (select count(*) from public.ranking_cache where challenge_id=c)<>2 then raise exception 'Week cache eviction';end if;
 if (select n from public.quota_counts(c,'00000000-0000-0000-0000-000000000002'))<>1 then raise exception 'Quota calculation changed';end if;
end$$;
set local role authenticated;
update public.activities set quantity=5 where id='40000000-0000-0000-0000-000000000989';
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
 if (j->>'points')::numeric is distinct from 30 or (j->>'quota_count')::int is distinct from 0 then raise exception 'Edit failed to remove quota and bonus: %',j;end if;
end$$;
delete from public.activities where id='40000000-0000-0000-0000-000000000988';
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.responsive_challenge')::uuid,current_setting('test.responsive_day')::date);
 if (j->>'points')::numeric is distinct from 10 or (j->>'quota_count')::int is distinct from 0 then raise exception 'Delete failed: %',j;end if;
end$$;
reset role;
rollback;
