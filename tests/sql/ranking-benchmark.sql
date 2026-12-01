-- Synthetic SQL benchmark, not a Supabase load test.
-- Runs on the isolated CI database; all generated accounts/data roll back.
begin;

create temporary table benchmark_users (
  idx integer primary key,
  id uuid not null
);
insert into benchmark_users
select n, gen_random_uuid() from generate_series(1,1000) n;
insert into auth.users(id,email,raw_user_meta_data)
select id,'benchmark-'||idx||'@example.test',
  jsonb_build_object('display_name','Benchmark '||idx)
from benchmark_users;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);

do $$
declare
  cohort integer;
  c uuid;
  rule uuid;
  d date := (now() at time zone 'America/Toronto')::date;
  started timestamptz;
  old_ms numeric;
  cold_ms numeric;
  warm_ms numeric;
  home_ms numeric;
  bundle jsonb;
  old_individual jsonb;
  old_teams jsonb;
begin
  foreach cohort in array array[100,250,500,1000] loop
    insert into public.challenges(name,starts_on,ends_on,status)
    values ('Benchmark '||cohort,d-28,d+1,'published') returning id into c;
    insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order)
    values (c,'Vélo','km',3,300,0,1) returning id into rule;
    insert into public.teams(challenge_id,name)
    select c,'Équipe '||n from generate_series(1,cohort/5) n;
    insert into public.memberships(challenge_id,user_id,team_id)
    select c,u.id,t.id from benchmark_users u
    join public.teams t on t.challenge_id=c and t.name='Équipe '||((u.idx-1)/5+1)
    where u.idx<=cohort;
    insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
    select c,u.id,rule,d-n*2,30+(u.idx%15)
    from benchmark_users u cross join generate_series(0,9) n
    where u.idx<=cohort;

    perform set_config('request.jwt.claim.sub',(select id::text from benchmark_users where idx=1),true);
    started := clock_timestamp();
    select coalesce(jsonb_agg(to_jsonb(x) order by x.points desc,x.name,x.id),'[]'::jsonb)
      into old_individual from public.leaderboard_with_quotas(c,d,false) x;
    select coalesce(jsonb_agg(to_jsonb(x) order by x.points desc,x.name,x.id),'[]'::jsonb)
      into old_teams from public.leaderboard_with_quotas(c,d,true) x;
    old_ms := 1000*extract(epoch from clock_timestamp()-started);

    started := clock_timestamp();
    bundle := public.ranking_bundle(c,d);
    cold_ms := 1000*extract(epoch from clock_timestamp()-started);
    if bundle->'individual' is distinct from old_individual or bundle->'teams' is distinct from old_teams then
      raise exception 'Benchmark equivalence failed for % members',cohort;
    end if;

    started := clock_timestamp();
    perform public.ranking_bundle(c,d) from generate_series(1,10);
    warm_ms := 100*extract(epoch from clock_timestamp()-started);
    started := clock_timestamp();
    perform public.my_dashboard_summary(c,d) from generate_series(1,10);
    home_ms := 100*extract(epoch from clock_timestamp()-started);

    raise notice 'BENCHMARK users=% activities=% legacy_ms=% cold_ms=% warm_ms=% dashboard_ms=%',cohort,cohort*10,round(old_ms,2),round(cold_ms,2),round(warm_ms,2),round(home_ms,2);
  end loop;
end;
$$;

rollback;
