-- Private overview, mixed sporting units, archived events and coach parity.
begin;
do $$begin if public.release_schema_version()<>90 then raise exception 'Wrong schema';end if;end$$;
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000990','overview-a@example.test','{"display_name":"Bilan A"}'),
 ('00000000-0000-0000-0000-000000000991','overview-b@example.test','{"display_name":"Bilan B"}'),
 ('00000000-0000-0000-0000-000000000992','overview-empty@example.test','{"display_name":"Bilan vide"}');
select set_config('test.overview_today',(now() at time zone 'America/Toronto')::date::text,true);
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,event_type) values
 ('10000000-0000-0000-0000-000000000990','Ancien challenge',current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'published','private','challenge'),
 ('10000000-0000-0000-0000-000000000991','Autre challenge',current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'published','public','challenge'),
 ('10000000-0000-0000-0000-000000000992','Programme privé',current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'draft','private','program'),
 ('10000000-0000-0000-0000-000000000993','Autre programme',current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'draft','private','program'),
 ('10000000-0000-0000-0000-000000000994','Brouillon',current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'draft','private','challenge');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values
 ('20000000-0000-0000-0000-000000000990','10000000-0000-0000-0000-000000000990','Course','km',1,10,0,1),
 ('20000000-0000-0000-0000-000000000991','10000000-0000-0000-0000-000000000991','course','km',2,null,0,1),
 ('20000000-0000-0000-0000-000000000992','10000000-0000-0000-0000-000000000991','Course','min',1,null,0,2);
insert into public.memberships(challenge_id,user_id)
select c.id,u.id from public.challenges c cross join (values
 ('00000000-0000-0000-0000-000000000990'::uuid),('00000000-0000-0000-0000-000000000991'::uuid)) u(id)
where c.id in ('10000000-0000-0000-0000-000000000990','10000000-0000-0000-0000-000000000991','10000000-0000-0000-0000-000000000992','10000000-0000-0000-0000-000000000993','10000000-0000-0000-0000-000000000994')
 and (c.id<>'10000000-0000-0000-0000-000000000993' or u.id='00000000-0000-0000-0000-000000000991');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values
 ('10000000-0000-0000-0000-000000000990','00000000-0000-0000-0000-000000000990','20000000-0000-0000-0000-000000000990',current_setting('test.overview_today')::date,20),
 ('10000000-0000-0000-0000-000000000991','00000000-0000-0000-0000-000000000990','20000000-0000-0000-0000-000000000991',current_setting('test.overview_today')::date,3.5),
 ('10000000-0000-0000-0000-000000000991','00000000-0000-0000-0000-000000000990','20000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date-35,40),
 ('10000000-0000-0000-0000-000000000990','00000000-0000-0000-0000-000000000991','20000000-0000-0000-0000-000000000990',current_setting('test.overview_today')::date,999);
insert into public.event_successes(challenge_id,title,scope,criterion,threshold,starts_on,ends_on,frequency)
values('10000000-0000-0000-0000-000000000990','Première activité','personal','activity_count',1,current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'once');
insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
values('10000000-0000-0000-0000-000000000990','Quota atteint','weekly_quotas',1,5,current_setting('test.overview_today')::date-50,current_setting('test.overview_today')::date+3,'daily');
update public.challenges set status='closed',archived=true where id='10000000-0000-0000-0000-000000000990';
insert into public.program_sessions(id,challenge_id,session_date,title,sport,unit,target,is_rest,cancelled) values
 ('40000000-0000-0000-0000-000000000990','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date,'Séance 1','Course','km',5,false,false),
 ('40000000-0000-0000-0000-000000000991','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date,'Séance 2','Course','km',10,false,false),
 ('40000000-0000-0000-0000-000000000992','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date-1,'Séance manquée','Vélo','min',30,false,false),
 ('40000000-0000-0000-0000-000000000993','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date+1,'Future','Course','km',5,false,false),
 ('40000000-0000-0000-0000-000000000994','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date,'Repos','','',null,true,false),
 ('40000000-0000-0000-0000-000000000995','10000000-0000-0000-0000-000000000992',current_setting('test.overview_today')::date,'Annulée','Course','km',5,false,true),
 ('40000000-0000-0000-0000-000000000996','10000000-0000-0000-0000-000000000993',current_setting('test.overview_today')::date,'Autre','Vélo','km',1,false,false);
update public.challenges set status='published',program_hide_future_weeks=true where id in ('10000000-0000-0000-0000-000000000992','10000000-0000-0000-0000-000000000993');
insert into public.program_activities(challenge_id,session_id,user_id,quantity) values
 ('10000000-0000-0000-0000-000000000992','40000000-0000-0000-0000-000000000990','00000000-0000-0000-0000-000000000990',8),
 ('10000000-0000-0000-0000-000000000992','40000000-0000-0000-0000-000000000991','00000000-0000-0000-0000-000000000990',5),
 ('10000000-0000-0000-0000-000000000992','40000000-0000-0000-0000-000000000990','00000000-0000-0000-0000-000000000991',100);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000990',true);
do $$declare j jsonb:=public.my_sport_overview(); e jsonb;begin
 if jsonb_array_length(j->'events')<>3 then raise exception 'Leaked inaccessible/draft event or lost archived event %',j;end if;
 if (select sum((m->>'activities')::int) from jsonb_array_elements(j->'months') m) is distinct from 3::bigint
 or (select sum((m->>'declarations')::int) from jsonb_array_elements(j->'months') m) is distinct from 2::bigint
 or (select sum((m->>'active_days')::int) from jsonb_array_elements(j->'months') m) is distinct from 2::bigint
 or (select sum((m->>'successes')::int) from jsonb_array_elements(j->'months') m) is distinct from 1::bigint
 then raise exception 'Activity/day/success aggregation mismatch %',j;end if;
 select x into e from jsonb_array_elements(j->'events') x where x->>'id'='10000000-0000-0000-0000-000000000992';
 if (e->>'planned')::int<>3 or (e->>'completed')::int<>1 or (e->>'partial')::int<>1 or (e->>'earned')::numeric<>1.5 then raise exception 'Adherence mismatch %',e;end if;
 if (select (x->>'points')::numeric from jsonb_array_elements(j->'events') x where x->>'id'='10000000-0000-0000-0000-000000000990') is distinct from 15::numeric then raise exception 'Event points differ from capped score + bonus %',j;end if;
 if (select sum((x->>'quantity')::numeric) from jsonb_array_elements(j->'sports') x where x->>'kind'='challenge' and x->>'unit'='km') is distinct from 23.5::numeric
 or (select sum((x->>'quantity')::numeric) from jsonb_array_elements(j->'sports') x where x->>'kind'='program' and x->>'unit'='km') is distinct from 13::numeric
 or (select sum((x->>'quantity')::numeric) from jsonb_array_elements(j->'sports') x where x->>'unit'='min') is distinct from 40::numeric
 then raise exception 'Sport volume or privacy failure %',j;end if;
 if jsonb_array_length(j->'recent_successes')<>1 then raise exception 'Missing success %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000992',true);
do $$declare j jsonb:=public.my_sport_overview();begin
 if j->'events'<>'[]'::jsonb or j->'months'<>'[]'::jsonb or j->'sports'<>'[]'::jsonb then raise exception 'New account not empty %',j;end if;
end$$;
reset role;
update public.profiles set suspended=true where id='00000000-0000-0000-0000-000000000990';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000990',true);
do $$begin
 begin perform public.my_sport_overview();raise exception 'Suspended account access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.my_sport_overview();raise exception 'Anonymous access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
