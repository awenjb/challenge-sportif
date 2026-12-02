-- Isolated synthetic benchmark; compare scoped and full computations.
begin;
create temp table scoped_users(idx int primary key,id uuid);
insert into scoped_users select n,gen_random_uuid() from generate_series(1,500) n;
insert into auth.users(id,email,raw_user_meta_data)
select id,'scoped-'||idx||'@example.test',jsonb_build_object('display_name','Scoped '||idx) from scoped_users;
do $$
declare c uuid;r uuid;u uuid;t uuid;d date:=date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-14;
 started timestamptz;global_ms numeric;scoped_ms numeric;ranking_ms numeric;global_rows jsonb;scoped_rows jsonb;j jsonb;
begin
 insert into public.challenges(name,starts_on,ends_on,status) values('Scoped benchmark',d,d+20,'published') returning id into c;
 insert into public.rules(challenge_id,label,unit,units_per_point,sort_order) values(c,'Marche','km',2,1) returning id into r;
 insert into public.teams(challenge_id,name) select c,'Scoped team '||n from generate_series(1,100)n;
 insert into public.memberships(challenge_id,user_id,team_id) select c,u.id,t.id from scoped_users u join public.teams t on t.challenge_id=c and t.name='Scoped team '||((u.idx-1)/5+1);
 insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) select c,u.id,r,d+n,4 from scoped_users u cross join generate_series(0,9)n;
 insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
 values(c,'Weekly','weekly_days',3,5,d,d+20,'daily'),(c,'Streak','streak',3,5,d,d+20,'daily'),(c,'Team','team_points',5,10,d,d+20,'daily');
 select id into u from scoped_users where idx=1;
 select team_id into t from public.memberships where challenge_id=c and user_id=u;
 perform set_config('request.jwt.claim.sub',u::text,true);
 started:=clock_timestamp();
 select coalesce(jsonb_agg(to_jsonb(b) order by b.bonus_id,b.user_id,b.activity_date),'[]'::jsonb) into global_rows from public.automatic_bonus_days(c) b where b.user_id=u;
 global_ms:=1000*extract(epoch from clock_timestamp()-started);
 started:=clock_timestamp();
 select coalesce(jsonb_agg(to_jsonb(b) order by b.bonus_id,b.user_id,b.activity_date),'[]'::jsonb) into scoped_rows from public.scoped_automatic_bonus_days(c,u,null) b;
 scoped_ms:=1000*extract(epoch from clock_timestamp()-started);
 if global_rows is distinct from scoped_rows or jsonb_array_length(scoped_rows)<>7 then raise exception 'Scoped personal bonus mismatch';end if;
 if exists((select * from public.automatic_bonus_days(c) b where b.user_id in(select user_id from public.memberships where challenge_id=c and team_id=t) except select * from public.scoped_automatic_bonus_days(c,null,t)) union all (select * from public.scoped_automatic_bonus_days(c,null,t) except select * from public.automatic_bonus_days(c) b where b.user_id in(select user_id from public.memberships where challenge_id=c and team_id=t))) then raise exception 'Scoped team bonus mismatch';end if;
 j:=public.my_team_details(c,d);
 if exists(select 1 from jsonb_array_elements(j->'members') m join public.score_members(c,d) s on s.user_id=(m->>'id')::uuid where (m->>'points')::numeric is distinct from s.points or (m->>'weekly_points')::numeric is distinct from s.weekly_points) then raise exception 'Team scores mismatch';end if;
 if exists(select 1 from jsonb_array_elements(public.automatic_bonus_rules(c,false)) b where jsonb_array_length(b->'earned_team_rows')<>0) then raise exception 'Metadata-only call returned earned rows';end if;
 if has_function_privilege('authenticated','public.scoped_automatic_bonus_days(uuid,uuid,uuid)','EXECUTE') or has_function_privilege('authenticated','public.scoped_group_bonus_days(uuid,uuid,uuid)','EXECUTE') then raise exception 'Internal scoring exposed';end if;
 started:=clock_timestamp();
 j:=public.ranking_bundle(c,d);
 ranking_ms:=1000*extract(epoch from clock_timestamp()-started);
 if jsonb_array_length(j->'individual')<>500 then raise exception 'Ranking missing participants';end if;
 raise notice 'SCOPED_BENCHMARK users=500 activities=5000 global_ms=% scoped_ms=% ranking_cold_ms=%',round(global_ms,2),round(scoped_ms,2),round(ranking_ms,2);
end$$;
rollback;
