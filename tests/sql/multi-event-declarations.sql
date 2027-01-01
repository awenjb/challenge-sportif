-- Shared declaration, independent scores and quotas, atomicity, permissions.
begin;
do $$begin if public.release_schema_version()<>91 then raise exception 'Wrong schema';end if;end$$;
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000001001','shared-a@example.test','{"display_name":"Partage A"}'),
 ('00000000-0000-0000-0000-000000001002','shared-b@example.test','{"display_name":"Partage B"}');
select set_config('test.shared_day',(now() at time zone 'America/Toronto')::date::text,true);
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,event_type)
select ('10000000-0000-0000-0000-00000000'||n)::uuid,name,current_setting('test.shared_day')::date-4,current_setting('test.shared_day')::date+4,status,'private',kind
from (values ('1001','Challenge A','published','challenge'),('1002','Challenge B','published','challenge'),
 ('1003','Autre unité','published','challenge'),('1004','Programme','draft','program'),
 ('1005','Événement privé','published','challenge'),('1006','Clos','closed','challenge')) t(n,name,status,kind);
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order)
select ('20000000-0000-0000-0000-00000000'||n)::uuid,('10000000-0000-0000-0000-00000000'||n)::uuid,label,unit,rate,cap,0,1
from (values ('1001','Course','km',1,10),('1002','course','km',4,null),('1003','Course','min',1,null),('1005','Course','km',1,null),('1006','Course','km',1,null)) t(n,label,unit,rate,cap);
insert into public.memberships(challenge_id,user_id)
select c.id,'00000000-0000-0000-0000-000000001001' from public.challenges c
where c.id in ('10000000-0000-0000-0000-000000001001','10000000-0000-0000-0000-000000001002','10000000-0000-0000-0000-000000001003','10000000-0000-0000-0000-000000001004','10000000-0000-0000-0000-000000001006');
insert into public.memberships(challenge_id,user_id) values ('10000000-0000-0000-0000-000000001001','00000000-0000-0000-0000-000000001002');
insert into public.program_sessions(id,challenge_id,session_date,title,sport,unit,target,is_rest,cancelled)
select ('40000000-0000-0000-0000-00000000'||n)::uuid,'10000000-0000-0000-0000-000000001004',current_setting('test.shared_day')::date,title,'Course',unit,10,false,cancelled
from (values ('1001','Séance 1','km',false),('1002','Séance 2','km',false),('1003','Autre unité','min',false),('1004','Annulée','km',true)) t(n,title,unit,cancelled);
update public.challenges set status='published' where id='10000000-0000-0000-0000-000000001004';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001001',true);
do $$
declare d date:=current_setting('test.shared_day')::date;
 a uuid:='10000000-0000-0000-0000-000000001001'; b uuid:='10000000-0000-0000-0000-000000001002';
 ra uuid:='20000000-0000-0000-0000-000000001001'; rb uuid:='20000000-0000-0000-0000-000000001002';
 s1 uuid:='40000000-0000-0000-0000-000000001001'; s2 uuid:='40000000-0000-0000-0000-000000001002';
 req uuid:='50000000-0000-0000-0000-000000001001'; req2 uuid:='50000000-0000-0000-0000-000000001002';
 opts jsonb; picks jsonb; result jsonb; overview jsonb; origin uuid;
begin
 opts:=public.my_declaration_targets(a,ra,'challenge',d);
 if jsonb_array_length(opts)<>3 or not exists(select 1 from jsonb_array_elements(opts) o where o->>'target_id'=rb::text)
 then raise exception 'Incorrect targets %',opts;end if;
 picks:=jsonb_build_array(jsonb_build_object('kind','challenge','target_id',rb),jsonb_build_object('kind','program','target_id',s1));
 -- Multiple choices in one program or incompatible targets are rejected without partial writes.
 begin
  perform public.declare_activity_across_events(a,ra,'challenge',d,20,'{}',picks||jsonb_build_array(jsonb_build_object('kind','program','target_id',s2)),req);
  raise exception 'Two program sessions accepted' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 begin
  perform public.declare_activity_across_events(a,ra,'challenge',d,20,'{}',jsonb_build_array(jsonb_build_object('kind','challenge','target_id','20000000-0000-0000-0000-000000001003')),req);
  raise exception 'Wrong unit accepted' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 result:=public.declare_activity_across_events(a,ra,'challenge',d,20,'{}',picks,req);
 origin:=(result->'activity'->>'id')::uuid;
 if (result->>'count')::int<>3 or origin is null then raise exception 'Incorrect write %',result;end if;
 result:=public.declare_activity_across_events(a,ra,'challenge',d,20,'{}',picks,req);
 if (result->'activity'->>'id')::uuid<>origin or (select count(*) from public.activities where challenge_id in (a,b))<>2 then raise exception 'Duplicate retry %',result;end if;
 opts:=public.my_declaration_targets(a,ra,'challenge',d);
 if jsonb_array_length(opts)<>2 or exists(select 1 from jsonb_array_elements(opts) o where o->>'target_id'=s1::text) then raise exception 'Declared session offered %',opts;end if;
 overview:=public.my_sport_overview();
 if (select sum((o->>'shared')::int) from jsonb_array_elements(overview->'months') o)<>1
 or (select sum((o->>'quantity')::numeric) from jsonb_array_elements(overview->'sports') o)<>20
 or (select (o->>'points')::numeric from jsonb_array_elements(overview->'events') o where o->>'id'=a::text)<>10
 or (select (o->>'points')::numeric from jsonb_array_elements(overview->'events') o where o->>'id'=b::text)<>5
 then raise exception 'Wrong shared volume or independent scores %',overview;end if;
 update public.activities set quantity=15 where id=origin;
 overview:=public.my_sport_overview();
 if (select sum((o->>'quantity')::numeric) from jsonb_array_elements(overview->'sports') o)<>35 then raise exception 'Independent edit lost %',overview;end if;
 delete from public.activities where id=origin;
 overview:=public.my_sport_overview();
 if (select sum((o->>'quantity')::numeric) from jsonb_array_elements(overview->'sports') o)<>20 then raise exception 'Independent deletion lost %',overview;end if;
 result:=public.declare_activity_across_events('10000000-0000-0000-0000-000000001004',s2,'program',d,3,'{}',jsonb_build_array(jsonb_build_object('kind','challenge','target_id',ra)),req2);
 if (result->>'count')::int<>2 then raise exception 'Program origin failed %',result;end if;
 overview:=public.my_sport_overview();
 if (select sum((o->>'quantity')::numeric) from jsonb_array_elements(overview->'sports') o)<>23 then raise exception 'Wrong program origin volume %',overview;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001002',true);
do $$declare d date:=current_setting('test.shared_day')::date; j jsonb;begin
 if public.my_declaration_targets('10000000-0000-0000-0000-000000001001','20000000-0000-0000-0000-000000001001','challenge',d)<>'[]'::jsonb then raise exception 'Single member saw private targets';end if;
 j:=public.declare_activity_across_events('10000000-0000-0000-0000-000000001001','20000000-0000-0000-0000-000000001001','challenge',d,2,'{}','[]','50000000-0000-0000-0000-000000001001');
 if (j->>'count')::int<>1 then raise exception 'Single event declaration failed %',j;end if;
 if (select count(*) from public.activities)<>1 then raise exception 'Other member activity leaked';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.my_declaration_targets(null,null,'challenge',null);raise exception 'Anon access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
