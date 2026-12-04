begin;
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000980','Feed CI',current_date-20,current_date+7,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values('20000000-0000-0000-0000-000000000980','10000000-0000-0000-0000-000000000980','Course','km',1,5,0,1);
insert into public.memberships(challenge_id,user_id) values ('10000000-0000-0000-0000-000000000980','00000000-0000-0000-0000-000000000002'),('10000000-0000-0000-0000-000000000980','00000000-0000-0000-0000-000000000003');
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('40000000-0000-0000-0000-000000000980','10000000-0000-0000-0000-000000000980','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000980',date_trunc('week',current_date::timestamp)::date-7,4),
 ('40000000-0000-0000-0000-000000000981','10000000-0000-0000-0000-000000000980','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000980',date_trunc('week',current_date::timestamp)::date-6,3),
 ('40000000-0000-0000-0000-000000000982','10000000-0000-0000-0000-000000000980','00000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000980',date_trunc('week',current_date::timestamp)::date-6,2);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000980'; j jsonb; e jsonb; begin
 j:=public.event_feed_page(c,'mine');
 if jsonb_array_length(j->'rows')<>2 then raise exception 'Mine filter failed %',j;end if;
 select x into e from jsonb_array_elements(j->'rows') x where x->>'id'='activity:40000000-0000-0000-0000-000000000981';
 if (e->>'points')::numeric is distinct from 1::numeric or e->>'quota_reached' is distinct from 'true' then raise exception 'Marginal score or quota failed %',e;end if;
 perform public.set_feed_reaction(c,'activity:40000000-0000-0000-0000-000000000982','clap');
 if public.feed_reaction_people(c,'activity:40000000-0000-0000-0000-000000000982')->0->>'reaction' is distinct from 'clap' then raise exception 'Reaction identity missing';end if;
 perform public.set_my_activity_visibility('private');
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000980';begin
 if exists(select 1 from jsonb_array_elements(public.event_feed_page(c)->'rows') e where e->>'user_id'='00000000-0000-0000-0000-000000000002') then raise exception 'Private feed leaked';end if;
 begin perform public.feed_reaction_people(c,'activity:40000000-0000-0000-0000-000000000980');raise exception 'Private reaction list exposed' using errcode='P0002';exception when others then if sqlstate='P0002' then raise;end if;end;
end$$;
reset role;
rollback;
