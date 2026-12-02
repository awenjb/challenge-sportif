begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.success_c',public.admin_create_edition('Succès honorifiques CI',current_date-14,current_date+7,'')::text,true);
select set_config('test.success_other',public.admin_create_edition('Autre succès CI',current_date-14,current_date+7,'')::text,true);
select set_config('test.success_rule',(select id::text from public.rules where challenge_id=current_setting('test.success_c')::uuid and label='Marche'),true);
select public.admin_set_moderator_events('00000000-0000-0000-0000-000000000003',array[current_setting('test.success_c')::uuid]);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select set_config('test.success_team',public.admin_save_success(current_setting('test.success_c')::uuid,null,'Tous marchent','','team','first_activity',current_setting('test.success_rule')::uuid,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','team')::text,true);
select public.admin_save_success(current_setting('test.success_c')::uuid,null,'Première marche','','personal','first_activity',current_setting('test.success_rule')::uuid,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','star');
select public.admin_save_success(current_setting('test.success_c')::uuid,null,'Polyvalence','','personal','diversity',null,2,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','trophy');
do $$begin
 begin perform public.admin_successes(current_setting('test.success_other')::uuid);raise exception 'Cross-event read' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.admin_set_success_enabled(current_setting('test.success_other')::uuid,current_setting('test.success_team')::uuid,false);raise exception 'Cross-event write' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.admin_set_status(current_setting('test.success_c')::uuid,'published');
select public.enroll(current_setting('test.success_c')::uuid);
select public.create_team(current_setting('test.success_c')::uuid,'Marcheurs');
select set_config('test.success_code',(select invite_code from public.my_team(current_setting('test.success_c')::uuid)),true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.success_c')::uuid,auth.uid(),current_setting('test.success_rule')::uuid,(now() at time zone 'America/Toronto')::date,4);
do $$declare c uuid:=current_setting('test.success_c')::uuid;j jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 if jsonb_array_length(j->'honors')<>1 or j->'honors'->0->>'label'<>'Première marche' then raise exception 'First activity or solo team failed: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.success_c')::uuid);
select public.join_team(current_setting('test.success_c')::uuid,current_setting('test.success_code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.success_c')::uuid,auth.uid(),current_setting('test.success_rule')::uuid,(now() at time zone 'America/Toronto')::date,4);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.success_c')::uuid,auth.uid(),id,(now() at time zone 'America/Toronto')::date,3 from public.rules where challenge_id=current_setting('test.success_c')::uuid and label='Vélo';
do $$declare c uuid:=current_setting('test.success_c')::uuid;j jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 if jsonb_array_length(j->'honors')<>3 then raise exception 'Team and diversity failed: %',j;end if;
 if (j->>'points')::numeric is distinct from (select (r->>'points')::numeric from jsonb_array_elements(public.ranking_bundle(c,current_date)->'individual') r where r->>'id'=auth.uid()::text) then raise exception 'Honors changed points';end if;
 if jsonb_array_length(public.participant_profile(c,'00000000-0000-0000-0000-000000000003',current_date,0)->'honors')<>2 then raise exception 'Teammate honors unavailable';end if;
 if jsonb_array_length(public.export_my_data()->'successes')<>3 then raise exception 'Export missing honors';end if;
 begin perform public.scoped_successes(c,auth.uid());raise exception 'Private success evaluator exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_successes(c);raise exception 'Participant admin access' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.admin_set_success_enabled(current_setting('test.success_c')::uuid,current_setting('test.success_team')::uuid,false);
do $$begin
 if jsonb_array_length(public.my_dashboard_summary(current_setting('test.success_c')::uuid,current_date)->'honors')<>1 then raise exception 'Disabled team honor retained';end if;
end$$;
rollback;

-- Exercise cumulative quantities, distinct sports, official weekly quotas,
-- points, recurring periods, streaks and actual earned bonuses.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.s_day',(now() at time zone 'America/Toronto')::date::text,true);
select set_config('test.s_monday',(date_trunc('week',current_setting('test.s_day')::date::timestamp)::date-7)::text,true);
select set_config('test.s_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.s_rule','20000000-0000-0000-0000-000000000001',true);
select public.admin_save_success(current_setting('test.s_c')::uuid,null,v.title,'','personal',v.criterion,v.rule_id,v.threshold,current_setting('test.s_monday')::date,current_setting('test.s_day')::date,array[1,2,3,4,5,6,7]::smallint[],v.frequency,'trophy')
from (values
 ('Pro des quotas','quota_count',null::uuid,1::numeric,'once'),
 ('Pro des bonus','bonus_count',null::uuid,1::numeric,'once'),
 ('Régulier','streak',null::uuid,3::numeric,'once'),
 ('Trois jours','weekly_days',null::uuid,3::numeric,'weekly'),
 ('Vélo 300','activity',current_setting('test.s_rule')::uuid,300::numeric,'once'),
 ('100 points sportifs','sport_points',null::uuid,100::numeric,'once'),
 ('Deux sorties','activity_count',null::uuid,2::numeric,'weekly')
) v(title,criterion,rule_id,threshold,frequency);
select set_config('test.s_bonus',public.admin_create_bonus(current_setting('test.s_c')::uuid,'Bonus pour test','',15,current_setting('test.s_day')::date,current_setting('test.s_day')::date)::text,true);
select set_config('test.s_token',(select b->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.s_c')::uuid)) b where b->>'id'=current_setting('test.s_bonus')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.s_c')::uuid,auth.uid(),current_setting('test.s_rule')::uuid,current_setting('test.s_monday')::date+n,100 from generate_series(0,2)n;
select public.claim_bonus(current_setting('test.s_token')::uuid);
do $$declare c uuid:=current_setting('test.s_c')::uuid; j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if jsonb_array_length(j->'honors') is distinct from 7 then raise exception 'Criteria mismatch: %',j->'honors';end if;
 if (select h->>'activity_date' from jsonb_array_elements(j->'honors') h where h->>'label'='Pro des quotas') is distinct from (current_setting('test.s_monday')::date+2)::text then raise exception 'Quota crossing date incorrect';end if;
 if (select h->>'activity_date' from jsonb_array_elements(j->'honors') h where h->>'label'='Pro des bonus') is distinct from current_setting('test.s_day') then raise exception 'Bonus award date incorrect';end if;
 if (j->>'points')::numeric is distinct from 135 then raise exception 'Success added points: %',j->>'points';end if;
end$$;
delete from public.activities where challenge_id=current_setting('test.s_c')::uuid and user_id=auth.uid() and activity_date=current_setting('test.s_monday')::date+2;
do $$declare j jsonb;begin
 j:=public.participant_profile(current_setting('test.s_c')::uuid,auth.uid(),current_date,0);
 if jsonb_array_length(j->'honors') is distinct from 2 then raise exception 'Recalculation after deletion incorrect: %',j->'honors';end if;
end$$;
rollback;
