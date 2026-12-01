-- Exercise advanced rules through the actual authenticated participant / ranking path.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.advanced',public.admin_create_challenge('Avancé CI',(now() at time zone 'America/Toronto')::date-21,(now() at time zone 'America/Toronto')::date+7)::text,true);
select public.admin_action('edit_challenge',jsonb_build_object('challenge_id',current_setting('test.advanced')::uuid,'name','Avancé CI','starts_on',(now() at time zone 'America/Toronto')::date-21,'ends_on',(now() at time zone 'America/Toronto')::date+7,'max_team_size',2,'team_scoring','average'));
select public.admin_action('save_rule',jsonb_build_object('challenge_id',current_setting('test.advanced')::uuid,'label','Paliers','unit','km','units_per_point',3,'full_rate_limit',300,'excess_rate',0.5,'second_rate_limit',600,'final_rate',0.25,'weekly_points_cap',155,'rounding','floor'));
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.advanced')::uuid and label='Paliers'),true);
select public.admin_set_status(current_setting('test.advanced')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.advanced')::uuid);
select public.create_team(current_setting('test.advanced')::uuid,'Paliers équipe');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.advanced')::uuid)),true);
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity)
select '40000000-0000-0000-0000-000000000004',current_setting('test.advanced')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date,720;
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity)
select '40000000-0000-0000-0000-000000000005',current_setting('test.advanced')::uuid,auth.uid(),current_setting('test.rule')::uuid,(now() at time zone 'America/Toronto')::date-7,60;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.advanced')::uuid);
select public.join_team(current_setting('test.advanced')::uuid,current_setting('test.code'));
do $$declare c uuid:=current_setting('test.advanced')::uuid; d date:=(now() at time zone 'America/Toronto')::date;begin
 if (select points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 175::numeric then raise exception 'Advanced individual total';end if;
 if (select weekly_points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 155::numeric then raise exception 'Advanced week cap';end if;
 if (select points from public.leaderboard(c,d,true) where name='Paliers équipe') is distinct from 87.5::numeric then raise exception 'Advanced team average';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
update public.activities set quantity=630 where id='40000000-0000-0000-0000-000000000004';
do $$declare c uuid:=current_setting('test.advanced')::uuid; d date:=(now() at time zone 'America/Toronto')::date;begin
 if (select weekly_points from public.leaderboard(c,d,false) where name='Coureur') is distinct from 152::numeric then raise exception 'Advanced score after update';end if;
 if (select weekly_points from public.leaderboard(c,d,true) where name='Paliers équipe') is distinct from 76::numeric then raise exception 'Advanced team score after update';end if;
end$$;
rollback;
