-- 082 regression checks run on the populated migration chain.
begin;
do $$
declare f text;
begin
 if public.release_schema_version()<>82 then raise exception 'Schema version mismatch';end if;
 if to_regclass('public.bonus_claims_challenge_user_date') is null or to_regclass('public.bonus_claims_challenge_user_day') is not null then
  raise exception 'Duplicate index cleanup failed';
 end if;
 foreach f in array array[
  'public.admin_create_challenge(text,date,date)',
  'public.admin_create_edition(text,date,date,text)',
  'public.admin_create_edition_v2(text,date,date,text,boolean,boolean,boolean)',
  'public.admin_create_edition_v3(text,date,date,text,text,boolean,boolean)',
  'public.admin_create_edition_v4(text,date,date,text,text,boolean,boolean,boolean,boolean,boolean)',
  'public.admin_set_group_bonus(uuid,numeric,integer)',
  'public.admin_update_rule(uuid,numeric,numeric,numeric)',
  'public.admin_snapshot(uuid,date)',
  'public.admin_activities_export_page(uuid,integer)',
  'public.admin_save_success(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text)',
  'public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text)',
  'public.admin_create_progress_bonus(uuid,text,text,numeric,numeric,date,date,text,boolean)',
  'public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean)',
  'public.automatic_bonus_rules(uuid)',
  'public.leaderboard(uuid,date,boolean)',
  'public.leaderboard_details(uuid,date,boolean)',
  'public.leaderboard_with_quotas(uuid,date,boolean)',
  'public.my_team(uuid)',
  'public.my_management_access()',
  'public.my_deletion_request()',
  'public.set_my_team_emblem(uuid,text)',
  'public.set_my_team_motto(uuid,text)'
 ] loop
  if has_function_privilege('authenticated',f,'execute') or has_function_privilege('anon',f,'execute') then
   raise exception 'Retired endpoint still exposed: %',f;
  end if;
 end loop;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prosecdef and has_function_privilege('anon',p.oid,'execute') and p.proname not in ('event_catalog','get_privacy_settings','get_site_home')) then
  raise exception 'Anonymous definer access expanded';
 end if;
end$$;

insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000982','Advisor CI',current_date-7,current_date+7,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,sort_order) values('20000000-0000-0000-0000-000000000982','10000000-0000-0000-0000-000000000982','Course','km',1,1);
insert into public.memberships(challenge_id,user_id) values
 ('10000000-0000-0000-0000-000000000982','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000982','00000000-0000-0000-0000-000000000003');
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('40000000-0000-0000-0000-000000000982','10000000-0000-0000-0000-000000000982','00000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000982',(now() at time zone 'America/Toronto')::date,2);

set local role anon;
do $$begin
 if public.get_site_home() is null or public.get_privacy_settings() is null or public.event_catalog() is null then
  raise exception 'Public portal RPC broken';
 end if;
 if (select count(*) from jsonb_object_keys(public.get_privacy_settings()))<>6 then raise exception 'Unexpected privacy fields';end if;
 begin perform public.my_app_context();raise exception 'Anonymous account RPC accepted' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$
declare c uuid:='10000000-0000-0000-0000-000000000982'; r uuid:='20000000-0000-0000-0000-000000000982'; other uuid:='00000000-0000-0000-0000-000000000003'; a uuid; changed integer;
begin
 if (select count(*) from public.profiles)<>1 or exists(select 1 from public.profiles where id<>auth.uid()) then raise exception 'Profile RLS changed';end if;
 if (select count(*) from public.memberships where challenge_id=c)<>1 then raise exception 'Membership RLS changed';end if;
 if exists(select 1 from public.activities where challenge_id=c) then raise exception 'Other activity exposed';end if;
 insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(c,auth.uid(),r,(now() at time zone 'America/Toronto')::date,3) returning id into a;
 update public.activities set quantity=4 where id=a;
 if (select quantity from public.activities where id=a) is distinct from 4::numeric then raise exception 'Own activity update failed';end if;
 update public.activities set quantity=99 where challenge_id=c and user_id=other;
 get diagnostics changed=row_count;
 if changed<>0 then raise exception 'Other activity updated';end if;
 delete from public.activities where challenge_id=c and user_id=other;
 get diagnostics changed=row_count;
 if changed<>0 then raise exception 'Other activity deleted';end if;
 begin
  insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(c,other,r,(now() at time zone 'America/Toronto')::date,1);
  raise exception 'Other activity inserted' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 begin
  update public.activities set user_id=other where id=a;
  raise exception 'Activity ownership changed' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 if public.ranking_bundle(c,current_date) is null or public.my_dashboard_summary(c,current_date) is null or public.my_account_overview() is null then raise exception 'Current RPCs broken';end if;
 begin perform public.admin_create_from_template('sports-club','Unauthorized',current_date,current_date+29,'','ocean','','shield:sapphire','public',true,true,true,null,'sum','standard');raise exception 'Unauthorized creation' using errcode='P0002';exception when insufficient_privilege then null;end;
 delete from public.activities where id=a;
 get diagnostics changed=row_count;
 if changed<>1 then raise exception 'Own activity deletion failed';end if;
end$$;
reset role;
-- Suspension must still prevent direct selection of event data.
update public.profiles set suspended=true where id='00000000-0000-0000-0000-000000000002';
set local role authenticated;
do $$begin
 if exists(select 1 from public.challenges) or exists(select 1 from public.memberships) or exists(select 1 from public.activities) then
  raise exception 'Suspension guard bypassed';
 end if;
end$$;
-- The new creation RPC still calls the now-internal legacy creation chain.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid;begin
 c:=public.admin_create_from_template('sports-club','Advisor template CI',current_date,current_date+29,'','ocean','','shield:sapphire','public',true,true,true,null,'sum','standard');
 if c is null then raise exception 'Admin creation chain broken';end if;
end$$;
rollback;
