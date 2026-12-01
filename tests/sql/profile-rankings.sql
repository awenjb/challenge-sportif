begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';r record;begin
 select * into r from public.leaderboard_details(c,(now() at time zone 'America/Toronto')::date,false) where id=auth.uid();
 if r.activity_count is distinct from 1::bigint or r.weekly_activity_count is distinct from 1::bigint or r.points is distinct from 20::numeric then raise exception 'Individual ranking count or score wrong';end if;
 if (select weekly_activity_count from public.leaderboard_details(c,(now() at time zone 'America/Toronto')::date-7,false) where id=auth.uid()) is distinct from 0::bigint then raise exception 'Weekly count wrong';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;begin
 j:=public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);
 if j is null or (j->>'total')::integer<>1 or jsonb_array_length(j->'rows')<>1 or j?'email' then raise exception 'Cross-team profile failed';end if;
end$$;
select public.enroll('10000000-0000-0000-0000-000000000001');
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (select activity_count from public.leaderboard_details(c,current_date,false) where id=auth.uid()) is distinct from 0::bigint then raise exception 'Zero participant count wrong';end if;
end$$;
select public.join_team('10000000-0000-0000-0000-000000000001','team1');
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (select activity_count from public.leaderboard_details(c,current_date,true) where id='30000000-0000-0000-0000-000000000001') is distinct from 1::bigint then raise exception 'Team count wrong';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.private',public.admin_create_edition('Profil brouillon CI',current_date-1,current_date+7,'')::text,true);
-- Insert a fixture membership as database owner to check that draft profiles and ranking data are protected.
reset role;
insert into public.memberships(challenge_id,user_id) values(current_setting('test.private')::uuid,'00000000-0000-0000-0000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.participant_profile(current_setting('test.private')::uuid,'00000000-0000-0000-0000-000000000002',current_date,0) is not null then raise exception 'Draft profile leaked';end if;
 if exists(select 1 from public.leaderboard_details(current_setting('test.private')::uuid,current_date,false)) then raise exception 'Draft ranks leaked';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.participant_profile('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002',current_date,0);raise exception 'Anonymous profile permitted' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.leaderboard_details('10000000-0000-0000-0000-000000000001',current_date,false);raise exception 'Anonymous ranking permitted' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
