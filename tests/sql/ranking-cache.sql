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
