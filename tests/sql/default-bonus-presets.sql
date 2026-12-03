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
-- New RPCs may not accept foreign or duplicate sports, and a featured selected bonus must name its sports.
do $$declare c uuid:=current_setting('test.bonus_c')::uuid; rid uuid; bid uuid;j jsonb;begin
 select r.id into rid from public.rules r where r.challenge_id=c and r.label='Yoga';
 begin
  perform public.admin_create_extended_bonus(c,'Invalid','selected_count',1,5,current_setting('test.bonus_today')::date,current_setting('test.bonus_today')::date,'daily',array[rid,rid]);
  raise exception 'Duplicate sports accepted' using errcode='P0002';
 exception when check_violation then null;end;
 begin
  perform public.admin_create_extended_bonus(c,'Invalid','selected_count',1,5,current_setting('test.bonus_today')::date,current_setting('test.bonus_today')::date,'daily',array[gen_random_uuid()]);
  raise exception 'Unknown sport accepted' using errcode='P0002';
 exception when check_violation then null;end;
 select (b->>'id')::uuid into bid from jsonb_array_elements(public.automatic_bonus_rules(c)) b where b->>'title'='Qui va piano va sano';
 perform public.admin_set_bonus_featured(c,'automatic',bid,true);
 j:=public.featured_bonuses(c);
 if not exists(select 1 from jsonb_array_elements(j) b where b->>'id'=bid::text and b->'selected_sports' @> '["Yoga","Pilates","Étirements"]'::jsonb) then raise exception 'Featured sports missing: %',j;end if;
end$$;
-- Hidden bonuses and unpublished editions must not leak into the participant catalogue.
select public.admin_save_collective_bonus(current_setting('test.bonus_c')::uuid,null,'Masqué test','','activity_count',null,1,1,current_setting('test.bonus_today')::date,current_setting('test.bonus_today')::date,array[1,2,3,4,5,6,7]::smallint[],'weekly',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if jsonb_array_length(public.collective_bonus_catalog(current_setting('test.bonus_c')::uuid))<>0 then raise exception 'Unpublished collective catalogue leaked';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_status(current_setting('test.bonus_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.bonus_c')::uuid);
do $$declare j jsonb:=public.collective_bonus_catalog(current_setting('test.bonus_c')::uuid);begin
 if jsonb_array_length(j)<>6 or not exists(select 1 from jsonb_array_elements(j) b where b->>'title'='Tous pour un' and b->>'participation_mode'='all') then raise exception 'Collective catalogue incomplete: %',j;end if;
 if jsonb_array_length(public.collective_bonus_catalog(current_setting('test.bonus_empty')::uuid))<>0 then raise exception 'Draft catalogue leaked';end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.bonus_c')::uuid,auth.uid(),r.id,current_setting('test.bonus_today')::date,case r.label when 'Course' then 25 when 'Vélo' then 62.5 else 5000 end
from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label in ('Course','Vélo','Natation');
reset role;
do $$declare c uuid:=current_setting('test.bonus_c')::uuid; u uuid:='00000000-0000-0000-0000-000000000002';begin
 if (select count(*) from public.scoped_automatic_bonus_days(c,u,null) where title in ('Jamais deux sans trois','Sur tous les fronts','À moitié plein'))<>3 then raise exception 'New personal bonus evaluation failed';end if;
 if exists(select 1 from public.scoped_automatic_bonus_days(c,u,null) where title in ('La semaine parfaite','Le compte est bon','Tour du propriétaire')) then raise exception 'Premature bonus';end if;
end$$;
-- Crossing all quotas and doing three different sports on two days must not duplicate weekly awards.
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select r.challenge_id,'00000000-0000-0000-0000-000000000002',r.id,current_setting('test.bonus_today')::date,case r.label when 'Course' then 25 when 'Vélo' then 62.5 else 5000 end
from public.rules r where r.challenge_id=current_setting('test.bonus_c')::uuid and r.label in ('Course','Vélo','Natation');
do $$declare c uuid:=current_setting('test.bonus_c')::uuid;u uuid:='00000000-0000-0000-0000-000000000002';begin
 if (select count(*) from public.scoped_automatic_bonus_days(c,u,null) where title in ('Jamais deux sans trois','Sur tous les fronts','À moitié plein','La semaine parfaite','Le compte est bon'))<>5 then raise exception 'Weekly quota or score thresholds wrong';end if;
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
