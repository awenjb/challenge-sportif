begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('private');
reset role;
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000001') on conflict do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; u uuid:='00000000-0000-0000-0000-000000000002'; j jsonb;begin
 j:=public.participant_profile(c,u,current_date,0);
 if j->>'can_view_activities' is distinct from 'false' or j->'sport_total' is distinct from 'null'::jsonb or j->'bonus_total' is distinct from 'null'::jsonb or j->'rows' is distinct from '[]'::jsonb or j->>'points' is null then raise exception 'Private profile score or details mismatch: %',j;end if;
 if exists(select 1 from public.activities where challenge_id=c and user_id=u) then raise exception 'Direct activity table leak';end if;
 if has_function_privilege('authenticated','public.scoped_activity_feed(uuid,uuid)','execute') or has_function_privilege('authenticated','public.scoped_successes(uuid,uuid)','execute') then raise exception 'Private helper exposed';end if;
end$$;
reset role;
do $$begin
 if has_schema_privilege('authenticated','event_private','usage') or has_function_privilege('authenticated','event_private.participant_profile(uuid,uuid,date,integer)','execute') then raise exception 'Private schema exposed';end if;
end$$;
set local role anon;
do $$begin
 if public.release_schema_version()<>75 then raise exception 'Wrong release contract';end if;
 if has_function_privilege('anon','public.my_sport_recap(uuid,date)','execute') or has_function_privilege('anon','public.participant_profile(uuid,uuid,date,integer)','execute') then raise exception 'Anonymous private API exposed';end if;
end$$;
reset role;
rollback;
