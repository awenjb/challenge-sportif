begin;
-- Five members: two, half (three), and all (five) must award on different dates.
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000901','collective901@example.test','{"display_name":"Membre 4"}'),
 ('00000000-0000-0000-0000-000000000902','collective902@example.test','{"display_name":"Membre 5"}');
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000901','Participation collective',(now() at time zone 'America/Toronto')::date-10,(now() at time zone 'America/Toronto')::date+10,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,sort_order) values('20000000-0000-0000-0000-000000000901','10000000-0000-0000-0000-000000000901','Vélo','km',3,1);
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000901','10000000-0000-0000-0000-000000000901','Équipe participation','participation901');
insert into public.memberships(challenge_id,user_id,team_id)
select '10000000-0000-0000-0000-000000000901',id,'30000000-0000-0000-0000-000000000901' from public.profiles where id in ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000901','00000000-0000-0000-0000-000000000902');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select m.challenge_id,m.user_id,'20000000-0000-0000-0000-000000000901',(now() at time zone 'America/Toronto')::date-6+(row_number() over(order by m.user_id))::int,3
from public.memberships m where m.challenge_id='10000000-0000-0000-0000-000000000901' and m.user_id<>'00000000-0000-0000-0000-000000000902';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_collective_bonus('10000000-0000-0000-0000-000000000901',null,'Deux','','first_activity',null,1,10,(now() at time zone 'America/Toronto')::date-10,(now() at time zone 'America/Toronto')::date+10,array[1,2,3,4,5,6,7]::smallint[],'once',true,'fixed',2);
select public.admin_save_collective_bonus('10000000-0000-0000-0000-000000000901',null,'Moitié','','first_activity',null,1,20,(now() at time zone 'America/Toronto')::date-10,(now() at time zone 'America/Toronto')::date+10,array[1,2,3,4,5,6,7]::smallint[],'once',true,'half',2);
select public.admin_save_collective_bonus('10000000-0000-0000-0000-000000000901',null,'Tous','','first_activity',null,1,40,(now() at time zone 'America/Toronto')::date-10,(now() at time zone 'America/Toronto')::date+10,array[1,2,3,4,5,6,7]::smallint[],'once',true);
select public.admin_save_collective_bonus('10000000-0000-0000-0000-000000000901',null,'Six','','first_activity',null,1,80,(now() at time zone 'America/Toronto')::date-10,(now() at time zone 'America/Toronto')::date+10,array[1,2,3,4,5,6,7]::smallint[],'once',true,'fixed',6);
reset role;
do $$declare c uuid:='10000000-0000-0000-0000-000000000901'; d date:=(now() at time zone 'America/Toronto')::date;begin
 if public.collective_required_members('half',2,5)<>3 or public.collective_required_members('half',2,2)<>2 or public.collective_required_members('all',2,1)<>2 then raise exception 'Required members mismatch';end if;
 if (select count(*) from public.collective_bonus_awards(c,null))<>2 then raise exception 'Unexpected number of awards';end if;
 if not exists(select 1 from public.collective_bonus_awards(c,null) a where a.points=10 and a.activity_date=d-4) or not exists(select 1 from public.collective_bonus_awards(c,null) a where a.points=20 and a.activity_date=d-3) then raise exception 'Award not dated at threshold crossing';end if;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000901';d date:=(now() at time zone 'America/Toronto')::date;j jsonb;begin
 j:=public.my_team_details(c,d);
 if (j->>'collective_bonus_points')::numeric<>30 then raise exception 'Collective score mismatch: %',j;end if;
 if not exists(select 1 from jsonb_array_elements(j->'collective_bonuses') b where b->>'title'='Moitié' and (b->>'required_members')::int=3 and b->>'earned_on' is not null) then raise exception 'Half progress card mismatch';end if;
 if not exists(select 1 from jsonb_array_elements(j->'collective_bonuses') b where b->>'title'='Six' and (b->>'required_members')::int=6 and b->>'earned_on' is null) then raise exception 'Impossible threshold card mismatch';end if;
end$$;
reset role;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000901','00000000-0000-0000-0000-000000000902','20000000-0000-0000-0000-000000000901',(now() at time zone 'America/Toronto')::date,3);
do $$declare c uuid:='10000000-0000-0000-0000-000000000901';begin
 if (select sum(a.points) from public.collective_bonus_awards(c,null) a)<>70 then raise exception 'All-members award missing';end if;
end$$;
rollback;
