-- End-to-end database regression: authenticated participants, existing/new editions and rankings.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.challenge',public.admin_create_challenge('Régression 0.2.1',(now() at time zone 'America/Toronto')::date-1,(now() at time zone 'America/Toronto')::date+7)::text,true);
select public.admin_set_status(current_setting('test.challenge')::uuid,'published');
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.challenge')::uuid and label='Vélo'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.challenge')::uuid);
select public.create_team(current_setting('test.challenge')::uuid,'Régression équipe');
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values('40000000-0000-0000-0000-000000000003',current_setting('test.challenge')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,60);
do $$declare c uuid:=current_setting('test.challenge')::uuid;d date:=(now() at time zone 'America/Toronto')::date;n integer;begin
 if not exists(select 1 from public.memberships where challenge_id=c and user_id=auth.uid()) then raise exception 'New membership missing';end if;
 if (select points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 20::numeric then raise exception 'New activity score wrong';end if;
 if (select points from public.leaderboard(c,d,true) where name='Régression équipe') is distinct from 20::numeric then raise exception 'New team score wrong';end if;
 update public.activities set quantity=120 where id='40000000-0000-0000-0000-000000000003';
 get diagnostics n=row_count;if n<>1 then raise exception 'Participant update failed';end if;
 if (select points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 40::numeric or (select weekly_points from public.leaderboard(c,d,true) where name='Régression équipe') is distinct from 40::numeric then raise exception 'Updated score stale';end if;
 delete from public.activities where id='40000000-0000-0000-0000-000000000003';
 get diagnostics n=row_count;if n<>1 then raise exception 'Participant delete failed';end if;
 if (select points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 0::numeric then raise exception 'Deleted score stale';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';d date:=(now() at time zone 'America/Toronto')::date;begin
 update public.activities set quantity=90 where id='40000000-0000-0000-0000-000000000001';
 if (select points from public.leaderboard(c,d,false) where name='Cycliste') is distinct from 30::numeric or (select points from public.leaderboard(c,d,true) where name='Équipe 1') is distinct from 30::numeric then raise exception 'Migrated challenge score stale';end if;
end$$;
rollback;
