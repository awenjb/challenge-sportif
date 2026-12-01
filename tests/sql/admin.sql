begin;
do $$begin
 if (select count(*) from public.profiles)<>4 or (select count(*) from public.activities)<>1 or (select count(*) from public.teams)<>1 or (select count(*) from public.admins)<>1 then raise exception 'Migration lost rows or did not repair profiles';end if;
 if (select points from public.score_members('10000000-0000-0000-0000-000000000001',current_date))<>20 then raise exception 'Migration changed historical score';end if;
end$$;
insert into auth.users(id,email,raw_user_meta_data) values('00000000-0000-0000-0000-000000000005','new@example.test','{"display_name":"Nouveau"}');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
do $$begin
 if not exists(select 1 from public.memberships where user_id=auth.uid()) then raise exception 'Enrollment failed';end if;
 begin
 perform public.admin_accounts('',0);raise exception 'Expected denial' using errcode='P0002';
 exception when raise_exception then null;end;
 begin
 perform public.admin_action('suspend','{"user_id":"00000000-0000-0000-0000-000000000002","value":true}');raise exception 'Expected denial' using errcode='P0002';
 exception when raise_exception then null;end;
 if exists(select 1 from public.activities) then raise exception 'Other user activity visible';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_accounts('',0);
select public.admin_snapshot('10000000-0000-0000-0000-000000000001',current_date);
select public.admin_activities('10000000-0000-0000-0000-000000000001',0,null);
select public.admin_action('suspend','{"user_id":"00000000-0000-0000-0000-000000000002","value":true}');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.app_active() or public.is_admin() or exists(select 1 from public.activities) then raise exception 'Suspension failed';end if;
 begin
 perform public.enroll('10000000-0000-0000-0000-000000000001');raise exception 'Expected denial' using errcode='P0002';
 exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_action('suspend','{"user_id":"00000000-0000-0000-0000-000000000002","value":false}');
select public.admin_audit_recent();
do $$declare c uuid;begin
 c:=public.admin_create_challenge('Brouillon CI',current_date-1,current_date+2);
 perform public.admin_action('edit_challenge',jsonb_build_object('challenge_id',c,'name','Brouillon CI','starts_on',current_date-1,'ends_on',current_date+2,'max_team_size',1,'team_scoring','average'));
 perform public.admin_action('save_rule',jsonb_build_object('challenge_id',c,'label','Aviron','unit','min','units_per_point',3,'full_rate_limit',null,'excess_rate',0.5));
 perform public.admin_set_status(c,'published');
 begin
 perform public.admin_action('save_rule',jsonb_build_object('challenge_id',c,'label','Interdit','unit','min','units_per_point',3,'excess_rate',0));raise exception 'Expected denial' using errcode='P0002';
 exception when raise_exception then null;end;
 perform public.admin_action('archive',jsonb_build_object('challenge_id',c));
 perform public.admin_action('delete_challenge',jsonb_build_object('challenge_id',c,'confirm_name','Brouillon CI'));
end$$;
rollback;
