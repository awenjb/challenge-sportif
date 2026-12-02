begin;
insert into auth.users(id,email,raw_user_meta_data) values('00000000-0000-0000-0000-000000000004','privacy-test@example.test','{"display_name":"Sans équipe"}') on conflict(id) do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';target uuid:='00000000-0000-0000-0000-000000000002';j jsonb;begin
 if public.participant_profile(c,target,current_date,0) is not null or public.participant_profile(c,target,current_date,50) is not null then raise exception 'Outsider profile disclosed';end if;
 if has_function_privilege('authenticated','public.scoped_automatic_bonus_days(uuid,uuid,uuid)','EXECUTE') or has_function_privilege('authenticated','public.activity_bonus_awards(uuid,uuid)','EXECUTE') or has_function_privilege('authenticated','public.score_members(uuid,date)','EXECUTE') then raise exception 'Internal scoring RPC exposed';end if;
 if exists(select 1 from public.activities where user_id=target) then raise exception 'Direct read bypasses RLS';end if;
 begin perform public.admin_save_privacy_settings('Test','Contact','privacy@example.test','Region','Retention');raise exception 'Nonadmin settings write' using errcode='P0002';exception when raise_exception then null;end;
 perform public.enroll(c);
 j:=public.participant_profile(c,target,current_date,0);
 if j is null or j->>'can_view_statistics' is distinct from 'false' or j->'statistics' is distinct from 'null'::jsonb or j->'favorite_activity' is distinct from 'null'::jsonb or j->'best_friend' is distinct from 'null'::jsonb or j->'bonus_rows' is distinct from '[]'::jsonb or jsonb_array_length(j->'rows')<>1 or j->'rows'->0?'earned_bonuses' then raise exception 'Cross-team restriction failed: %',j;end if;
 if public.participant_profile(c,target,current_date,50)->>'can_view_statistics' is distinct from 'false' then raise exception 'Pagination visibility bypass';end if;
 perform public.join_team(c,'team1');
 j:=public.participant_profile(c,target,current_date,0);
 if j->>'can_view_statistics' is distinct from 'true' or j->'statistics' is null or j->'statistics'='null'::jsonb then raise exception 'Teammate stats hidden';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
 perform public.enroll(c);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
 j:=public.participant_profile(c,'00000000-0000-0000-0000-000000000004',current_date,0);
 if j is null or j->>'can_view_statistics' is distinct from 'false' or j->'statistics' is distinct from 'null'::jsonb or j->'bonus_rows' is distinct from '[]'::jsonb then raise exception 'Profile without team must not expose statistics: %',j;end if;
 j:=public.export_my_data();
 if j->'account'->>'id' is distinct from auth.uid()::text or jsonb_array_length(j->'activities')<>0 or j::text like '%rider@example.test%' then raise exception 'Export leaks data';end if;
 begin perform public.admin_deletion_requests();raise exception 'Nonadmin list allowed' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.request_my_account_deletion('wrong');raise exception 'Confirmation bypass' using errcode='P0002';exception when raise_exception then null;end;
 perform public.request_my_account_deletion('SUPPRIMER');
 if public.my_deletion_request() is null then raise exception 'Request missing';end if;
 perform public.cancel_my_account_deletion();
 if public.my_deletion_request() is not null then raise exception 'Request cancellation failed';end if;
 perform public.request_my_account_deletion('SUPPRIMER');
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
update public.activities set group_member_ids=array['00000000-0000-0000-0000-000000000003'::uuid] where id='40000000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 if jsonb_array_length(public.admin_deletion_requests())<>1 then raise exception 'Admin cannot see request';end if;
 perform public.admin_save_privacy_settings('Test organization','Responsable','privacy@example.test','Test region','Test retention');
end$$;
reset role;
delete from auth.users where id='00000000-0000-0000-0000-000000000003';
do $$begin
 if exists(select 1 from public.profiles where id='00000000-0000-0000-0000-000000000003') or exists(select 1 from public.account_deletion_requests) or exists(select 1 from public.activities where '00000000-0000-0000-0000-000000000003'::uuid=any(group_member_ids)) then raise exception 'Account deletion cleanup failed';end if;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.app_active() or public.export_my_data() is not null or public.participant_profile('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002',current_date,0) is not null then raise exception 'Deleted account JWT retains data access';end if;
end$$;
reset role;
set local role anon;
do $$begin
 if public.get_privacy_settings()->>'organization' is distinct from 'Test organization' then raise exception 'Public policy unavailable';end if;
 begin perform public.export_my_data();raise exception 'Anonymous export allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.request_my_account_deletion('SUPPRIMER');raise exception 'Anonymous request allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
