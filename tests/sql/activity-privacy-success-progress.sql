begin;
-- Existing fixture supplies a member, team and activities.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; u uuid:=auth.uid(); j jsonb;begin
 if public.set_my_activity_visibility('private')<>'private' then raise exception 'Private setting failed';end if;
 j:=public.participant_profile(c,u,current_date,0);
 if j is null or j->>'activity_visibility'<>'private' or j->>'can_view_activities'<>'true' or jsonb_typeof(j->'success_progress')<>'object' then raise exception 'Own profile visibility or progress failed: %',j;end if;
 begin perform public.set_my_activity_visibility('invalid');raise exception 'Invalid visibility accepted' using errcode='P0002';exception when others then if sqlstate='P0002' then raise;end if;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; u uuid:='00000000-0000-0000-0000-000000000002'; j jsonb; f jsonb;begin
 j:=public.participant_profile(c,u,current_date,0);
 if j is null or j->>'can_view_activities'<>'false' or j->'rows'<>'[]'::jsonb or j->'statistics'<>'null'::jsonb or j->'success_catalog' is null or j ? 'activity_visibility' or j ? 'success_progress' then raise exception 'Private history exposed: %',j;end if;
 f:=public.event_feed_page(c,'all',null,null,30);
 if exists(select 1 from jsonb_array_elements(f->'rows') e where e->>'kind'='activity' and e->>'user_id'=u::text) then raise exception 'Private feed activity exposed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('team');
select public.set_my_activity_visibility('all');
reset role;
rollback;
