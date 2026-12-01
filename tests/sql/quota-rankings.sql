begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,240),
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,30),
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date-7,300),
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date-14,60);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';r record;begin
 select * into r from public.leaderboard_with_quotas(c,current_date,false) where id=auth.uid();
 if r.quota_count is distinct from 2::bigint or r.points is distinct from 220::numeric or r.activity_count is distinct from 5::bigint then raise exception 'Cumulative quota/score/count mismatch: %',r;end if;
 if (select quota_count from public.leaderboard_with_quotas(c,current_date-7,false) where id=auth.uid()) is distinct from 2::bigint then raise exception 'Cumulative quota changed with selected week';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
select public.join_team('10000000-0000-0000-0000-000000000001','team1');
do $$begin
 if (select quota_count from public.leaderboard_with_quotas('10000000-0000-0000-0000-000000000001',current_date,false) where id=auth.uid()) is distinct from 0::bigint then raise exception 'Empty participant quota wrong';end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,300);
do $$begin
 if (select quota_count from public.leaderboard_with_quotas('10000000-0000-0000-0000-000000000001',current_date,true) where id='30000000-0000-0000-0000-000000000001') is distinct from 3::bigint then raise exception 'Team quota sum wrong';end if;
end$$;
reset role;
update public.rules set weekly_points_cap=20 where id='20000000-0000-0000-0000-000000000001';
update public.challenges set team_scoring='average' where id='10000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$begin
 if (select quota_count from public.leaderboard_with_quotas('10000000-0000-0000-0000-000000000001',current_date,true) where id='30000000-0000-0000-0000-000000000001') is distinct from 4::bigint then raise exception 'Cap-only quota or double-count or average team quota wrong';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.draft',public.admin_create_edition('Quota brouillon CI',current_date-1,current_date+7,'')::text,true);
reset role;
insert into public.memberships(challenge_id,user_id) values(current_setting('test.draft')::uuid,'00000000-0000-0000-0000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if exists(select 1 from public.leaderboard_with_quotas(current_setting('test.draft')::uuid,current_date,false)) then raise exception 'Draft quotas leaked';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.leaderboard_with_quotas('10000000-0000-0000-0000-000000000001',current_date,false);raise exception 'Anonymous quota access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
