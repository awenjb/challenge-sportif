begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$
declare c uuid := '10000000-0000-0000-0000-000000000001';
  d date := (now() at time zone 'America/Toronto')::date; j jsonb; expected jsonb;
begin
  j := public.ranking_bundle(c,d);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.points desc,x.name,x.id),'[]'::jsonb)
    into expected from public.leaderboard_with_quotas(c,d,false) x;
  if j->'individual' is distinct from expected then raise exception 'Individual ranks changed: % vs %',j,expected; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.points desc,x.name,x.id),'[]'::jsonb)
    into expected from public.leaderboard_with_quotas(c,d,true) x;
  if j->'teams' is distinct from expected then raise exception 'Team ranks changed'; end if;
  if (public.my_dashboard_summary(c,d)->'team'->>'points')::numeric is distinct from 20::numeric then raise exception 'Dashboard score mismatch'; end if;
  if public.my_team_peers(c) is distinct from '[]'::jsonb then raise exception 'Peers mismatch'; end if;
  begin perform public.cached_ranking_members(c,d); raise exception 'Private cache RPC accessible' using errcode='P0002'; exception when insufficient_privilege then null; end;
end $$;

-- A second read is a cache hit, and an activity write invalidates it.
reset role;
create temporary table saved_cache as select * from public.ranking_cache;
set local role authenticated;
select public.ranking_bundle('10000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date);
reset role;
do $$begin
 if (select computed_at from public.ranking_cache) is distinct from (select computed_at from saved_cache) then raise exception 'Cache hit recomputed'; end if;
end$$;
set local role authenticated;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,240);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; d date:=(now() at time zone 'America/Toronto')::date;j jsonb;begin
 j:=public.my_dashboard_summary(c,d);
 if (j->>'quota_count')::int is distinct from 1 or (j->'team'->>'points')::numeric is distinct from 100::numeric then raise exception 'Write invalidation failed: %',j;end if;
 if (public.ranking_bundle(c,d-7)->'individual'->0->>'weekly_points')::numeric is distinct from 0::numeric then raise exception 'Week cache contamination';end if;
end$$;
-- Names are live; renaming does not require invalidating the scoring cache.
select public.rename_my_profile('Cycliste renommé');
do $$begin
 if public.ranking_bundle('10000000-0000-0000-0000-000000000001',current_date)->'individual'->0->>'name' is distinct from 'Cycliste renommé' then raise exception 'Stale profile name';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.ranking_bundle('10000000-0000-0000-0000-000000000001',current_date);raise exception 'Anonymous cache access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;

-- Exercise invalidation of all bonus sources, team membership and write kinds.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.cache_c',public.admin_create_edition('Cache bonus CI',current_date-14,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.cache_c')::uuid,10,1);
select set_config('test.cache_rule',(select id::text from public.rules where challenge_id=current_setting('test.cache_c')::uuid and label='Marche'),true);
select set_config('test.cache_event',public.admin_create_bonus(current_setting('test.cache_c')::uuid,'QR cache','',15,current_date-1,current_date+1)::text,true);
select set_config('test.cache_token',(select x->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.cache_c')::uuid)) x where x->>'id'=current_setting('test.cache_event')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date) is not null then raise exception 'Draft cache leaked';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_status(current_setting('test.cache_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.cache_c')::uuid);
select public.create_team(current_setting('test.cache_c')::uuid,'Cache équipe');
select set_config('test.cache_code',(select invite_code from public.my_team(current_setting('test.cache_c')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.cache_c')::uuid);
select public.join_team(current_setting('test.cache_c')::uuid,current_setting('test.cache_code'));
select public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date);
select public.claim_bonus(current_setting('test.cache_token')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
values (current_setting('test.cache_c')::uuid,auth.uid(),current_setting('test.cache_rule')::uuid,(now() at time zone 'America/Toronto')::date,4,array['00000000-0000-0000-0000-000000000002'::uuid]);
do $$declare c uuid:=current_setting('test.cache_c')::uuid;j jsonb;begin
 j:=public.ranking_bundle(c,current_date);
 if (j->'teams'->0->>'points')::numeric is distinct from 27::numeric then raise exception 'QR/group invalidation wrong: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.cache_auto',public.admin_create_automatic_bonus(current_setting('test.cache_c')::uuid,'Auto cache',current_setting('test.cache_rule')::uuid,3,5,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily')::text,true);
do $$begin
 if (public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date)->'teams'->0->>'points')::numeric is distinct from 32::numeric then raise exception 'Auto creation invalidation failed';end if;
end$$;
select public.admin_set_automatic_bonus_enabled(current_setting('test.cache_auto')::uuid,false);
do $$begin
 if (public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date)->'teams'->0->>'points')::numeric is distinct from 27::numeric then raise exception 'Auto disable invalidation failed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
update public.activities set quantity=6 where challenge_id=current_setting('test.cache_c')::uuid and user_id=auth.uid();
do $$begin
 if (public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date)->'teams'->0->>'points')::numeric is distinct from 28::numeric then raise exception 'Activity update invalidation failed';end if;
end$$;
delete from public.activities where challenge_id=current_setting('test.cache_c')::uuid and user_id=auth.uid();
do $$begin
 if (public.ranking_bundle(current_setting('test.cache_c')::uuid,current_date)->'teams'->0->>'points')::numeric is distinct from 15::numeric then raise exception 'Activity delete invalidation failed';end if;
end$$;
rollback;
