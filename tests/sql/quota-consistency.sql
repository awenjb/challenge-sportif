-- Final-schema integration: zero limits, exact decimal crossing, partial
-- single-activity and multisport success progress, collective and feed tags.
begin;
do $$begin if public.release_schema_version()<>89 then raise exception 'Schema version incorrect';end if;end$$;
select set_config('test.quota_c','10000000-0000-0000-0000-000000000989',true);
select set_config('test.quota_day',(now() at time zone 'America/Toronto')::date::text,true);
insert into public.challenges(id,name,starts_on,ends_on,status)
values(current_setting('test.quota_c')::uuid,'Quotas cohérents CI',current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'draft');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,weekly_points_cap,sort_order) values
 ('20000000-0000-0000-0000-000000000991',current_setting('test.quota_c')::uuid,'Marche','km',1,30,0,null,1),
 ('20000000-0000-0000-0000-000000000992',current_setting('test.quota_c')::uuid,'Quota nul','km',1,0,1,null,2),
 ('20000000-0000-0000-0000-000000000993',current_setting('test.quota_c')::uuid,'Plafond nul','km',1,null,0,0,3),
 ('20000000-0000-0000-0000-000000000994',current_setting('test.quota_c')::uuid,'Plafond positif','km',1,null,0,10,4);
insert into public.teams(id,challenge_id,name) values('30000000-0000-0000-0000-000000000989',current_setting('test.quota_c')::uuid,'Équipe quota');
insert into public.memberships(challenge_id,user_id,team_id) values
 (current_setting('test.quota_c')::uuid,'00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000989'),
 (current_setting('test.quota_c')::uuid,'00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000989');
insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency) values
 (current_setting('test.quota_c')::uuid,'Quota complet','weekly_quotas',1,5,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'daily'),
 (current_setting('test.quota_c')::uuid,'Demi quota','half_quotas',1,2,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'daily');
insert into public.event_successes(id,challenge_id,title,scope,criterion,threshold,starts_on,ends_on,frequency,rule_id,required_rule_ids) values
 ('50000000-0000-0000-0000-000000000991',current_setting('test.quota_c')::uuid,'Quota','personal','quota_count',1,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'once',null,'{}'),
 ('50000000-0000-0000-0000-000000000992',current_setting('test.quota_c')::uuid,'Une grande marche','personal','single_activity',28,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'once','20000000-0000-0000-0000-000000000991','{}'),
 ('50000000-0000-0000-0000-000000000993',current_setting('test.quota_c')::uuid,'Deux sports','personal','specific_sports',2,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'once',null,array['20000000-0000-0000-0000-000000000991'::uuid,'20000000-0000-0000-0000-000000000992'::uuid]);
insert into public.collective_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
values(current_setting('test.quota_c')::uuid,'Quota collectif','quota_count',1,7,current_setting('test.quota_day')::date-14,current_setting('test.quota_day')::date+7,'weekly');
update public.challenges set status='published' where id=current_setting('test.quota_c')::uuid;

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('40000000-0000-0000-0000-000000000991',current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000992',current_setting('test.quota_day')::date,10),
 ('40000000-0000-0000-0000-000000000992',current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000993',current_setting('test.quota_day')::date,100);
do $$declare c uuid:=current_setting('test.quota_c')::uuid;j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_setting('test.quota_day')::date,0);
 if (j->>'quota_count')::int is distinct from 0 or (j->'success_progress'->'50000000-0000-0000-0000-000000000991'->>'value')::numeric is distinct from 0
 or (j->'success_progress'->'50000000-0000-0000-0000-000000000993'->>'value')::numeric is distinct from 1 then raise exception 'Zero quota / single sport mismatch %',j;end if;
 j:=public.my_dashboard_summary(c,current_setting('test.quota_day')::date);
 if (j->>'points')::numeric is distinct from 10 or (j->>'quota_count')::int is distinct from 0 then raise exception 'Zero thresholds modified score %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values(current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000992',current_setting('test.quota_day')::date,20);
reset role;
do $$declare c uuid:=current_setting('test.quota_c')::uuid;begin
 if exists(select 1 from public.collective_bonus_awards(c,null)) then raise exception 'Zero quotas yielded collective bonus';end if;
 if exists(select 1 from public.quota_counts(c,null)) then raise exception 'Zero quotas counted in profile';end if;
end$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('40000000-0000-0000-0000-000000000993',current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000991',current_setting('test.quota_day')::date,0.2),
 ('40000000-0000-0000-0000-000000000994',current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000991',current_setting('test.quota_day')::date,25.9),
 ('40000000-0000-0000-0000-000000000995',current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000991',current_setting('test.quota_day')::date,3.9);
do $$declare c uuid:=current_setting('test.quota_c')::uuid;j jsonb;d jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_setting('test.quota_day')::date,0);
 if (j->>'quota_count')::int is distinct from 1
 or (j->'success_progress'->'50000000-0000-0000-0000-000000000992'->>'value')::numeric is distinct from 25.9
 or (j->'success_progress'->'50000000-0000-0000-0000-000000000993'->>'value')::numeric is distinct from 2
 or jsonb_array_length(j->'honors') is distinct from 2 then raise exception 'Decimal crossing or success progress mismatch %',j;end if;
 d:=public.my_dashboard_summary(c,current_setting('test.quota_day')::date);
 if (d->>'points')::numeric is distinct from 47 or (d->>'quota_count')::int is distinct from 1 then raise exception 'Quota bonuses not paid once %',d;end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values(current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000994',current_setting('test.quota_day')::date,12);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.quota_c')::uuid,current_setting('test.quota_day')::date);
 if (j->>'points')::numeric is distinct from 57 or (j->>'quota_count')::int is distinct from 2 then raise exception 'Positive cap missing or duplicate automatic bonus %',j;end if;
end$$;
reset role;
do $$declare c uuid:=current_setting('test.quota_c')::uuid;u uuid:='00000000-0000-0000-0000-000000000002';j jsonb;begin
 j:=event_private.decorate_feed(c,'[{"id":"activity:40000000-0000-0000-0000-000000000991","kind":"activity"},{"id":"activity:40000000-0000-0000-0000-000000000994","kind":"activity"},{"id":"activity:40000000-0000-0000-0000-000000000995","kind":"activity"}]'::jsonb,u);
 if j->0->>'quota_reached' is distinct from 'false' or j->1->>'quota_reached' is distinct from 'false' or j->2->>'quota_reached' is distinct from 'true'
 then raise exception 'Quota feed tags mismatch %',j;end if;
 if (select n from public.quota_counts(c,u)) is distinct from 2::bigint then raise exception 'Quota count mismatch';end if;
 if exists(select 1 from public.collective_bonus_awards(c,null)) then raise exception 'Collective bonus before second member crossed quota';end if;
end$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values(current_setting('test.quota_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000991',current_setting('test.quota_day')::date,30);
reset role;
do $$declare c uuid:=current_setting('test.quota_c')::uuid;begin
 if (select coalesce(sum(points),0) from public.collective_bonus_awards(c,null)) is distinct from 7::numeric then raise exception 'Collective quota award missing';end if;
end$$;
rollback;
