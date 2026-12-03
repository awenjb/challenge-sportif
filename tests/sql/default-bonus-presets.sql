begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.bonus_today',(now() at time zone 'America/Toronto')::date::text,true);
select set_config('test.bonus_c',public.admin_create_edition_v4('Bonus défaut CI',current_setting('test.bonus_today')::date-30,current_setting('test.bonus_today')::date+7,'','balanced',true,true,true,true,true)::text,true);
select set_config('test.bonus_empty',public.admin_create_edition_v4('Sans bonus CI',current_date,current_date+30,'','balanced',false,false,false,false,false)::text,true);
do $$declare c uuid:=current_setting('test.bonus_c')::uuid;e uuid:=current_setting('test.bonus_empty')::uuid;begin
 if jsonb_array_length(public.automatic_bonus_rules(c))<>12 or jsonb_array_length(public.admin_collective_bonuses(c))<>6 then raise exception 'Missing default bonuses';end if;
 if not exists(select 1 from public.challenges where id=c and group_bonus_points=10 and group_bonus_min_members=3 and group_bonus_weekly_limit=2) then raise exception 'Group configuration wrong';end if;
 if jsonb_array_length(public.automatic_bonus_rules(e))<>0 or jsonb_array_length(public.admin_collective_bonuses(e))<>0 then raise exception 'Opt out failed';end if;
 if exists(select 1 from public.challenges where id=e and group_bonus_points<>0) then raise exception 'Group opt out failed';end if;
end$$;
select public.admin_set_status(current_setting('test.bonus_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.bonus_c')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.bonus_c')::uuid,auth.uid(),r.id,current_setting('test.bonus_today')::date,case r.label when 'Course' then 25 when 'Vélo' then 62.5 else 5000 end
from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label in ('Course','Vélo','Natation');
reset role;
do $$declare c uuid:=current_setting('test.bonus_c')::uuid; u uuid:='00000000-0000-0000-0000-000000000002';begin
 if (select count(*) from public.scoped_automatic_bonus_days(c,u,null) where title in ('Jamais deux sans trois','Sur tous les fronts','À moitié plein'))<>3 then raise exception 'New personal bonus evaluation failed';end if;
 if exists(select 1 from public.scoped_automatic_bonus_days(c,u,null) where title in ('La semaine parfaite','Le compte est bon','Tour du propriétaire')) then raise exception 'Premature bonus';end if;
end$$;
-- Use the previous complete calendar week to distinguish same-day from same-week.
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000963',current_setting('test.bonus_c')::uuid,'Bonus test','bonus963');
insert into public.memberships(challenge_id,user_id,team_id) values(current_setting('test.bonus_c')::uuid,'00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000963');
update public.memberships set team_id='30000000-0000-0000-0000-000000000963' where challenge_id=current_setting('test.bonus_c')::uuid and user_id='00000000-0000-0000-0000-000000000002';
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select r.challenge_id,'00000000-0000-0000-0000-000000000002',r.id,date_trunc('week',current_setting('test.bonus_today')::date::timestamp)::date-7,1,array['00000000-0000-0000-0000-000000000003'::uuid] from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label='Course';
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select r.challenge_id,'00000000-0000-0000-0000-000000000003',r.id,date_trunc('week',current_setting('test.bonus_today')::date::timestamp)::date-6,1,array['00000000-0000-0000-0000-000000000002'::uuid] from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label='Course';
do $$declare c uuid:=current_setting('test.bonus_c')::uuid;begin
 if exists(select 1 from public.collective_bonus_awards(c,null) a join public.collective_bonuses b on b.id=a.bonus_id where b.criterion='same_day') then raise exception 'Different days awarded same-day bonus';end if;
 if not exists(select 1 from public.collective_bonus_awards(c,null) a join public.collective_bonuses b on b.id=a.bonus_id where b.criterion='group_activity') then raise exception 'Group activity bonus missing';end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select r.challenge_id,'00000000-0000-0000-0000-000000000003',r.id,date_trunc('week',current_setting('test.bonus_today')::date::timestamp)::date-7,1 from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label='Course';
do $$declare c uuid:=current_setting('test.bonus_c')::uuid;begin
 if (select count(*) from public.collective_bonus_awards(c,null) a join public.collective_bonuses b on b.id=a.bonus_id where b.criterion='same_day')<>1 then raise exception 'Same day award missing or duplicated';end if;
end$$;
rollback;
