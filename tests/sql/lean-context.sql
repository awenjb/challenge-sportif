begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;begin
 j:=public.my_app_context();
 if j->'profile'->>'display_name' is distinct from 'Cycliste' or j->>'is_admin' is distinct from 'false' or j->'event_ids' is distinct from '[]'::jsonb then raise exception 'Context mismatch: %',j;end if;
 j:=public.my_edition_context(c);
 if j->'team'->>'invite_code' is distinct from 'team1' or j->'member'->>'team_id' is distinct from '30000000-0000-0000-0000-000000000001' then raise exception 'Membership context mismatch';end if;
 begin perform public.admin_activities_export_page(c,0);raise exception 'Unauthorised export' using errcode='P0002';exception when raise_exception then null;end;
 begin perform public.admin_panel_snapshot(c,current_date,'rules');raise exception 'Unauthorised snapshot' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;expected jsonb;begin
 j:=public.admin_panel_snapshot(c,current_date,'scores');
 select coalesce(jsonb_agg(to_jsonb(l)),'[]'::jsonb) into expected from public.leaderboard(c,current_date,false) l;
 if j->'individual' is distinct from expected then raise exception 'Individual ranking mismatch';end if;
 select coalesce(jsonb_agg(to_jsonb(l)),'[]'::jsonb) into expected from public.leaderboard(c,current_date,true) l;
 if j->'team_ranks' is distinct from expected then raise exception 'Team ranking mismatch';end if;
 if jsonb_array_length(public.admin_activities_export_page(c,0)->'rows')<>1 or jsonb_array_length(public.admin_activities_export_page(c,500)->'rows')<>0 then raise exception 'Export pagination mismatch';end if;
 j:=public.admin_panel_snapshot(c,current_date,'activities');
 if jsonb_array_length(j->'members')<>1 or j->'individual' is distinct from '[]'::jsonb then raise exception 'Activity metadata mismatch';end if;
 j:=public.admin_panel_snapshot(c,current_date,'rules');
 if jsonb_array_length(j->'rules')<>1 or j->'members' is distinct from '[]'::jsonb then raise exception 'Rules metadata mismatch';end if;
 perform public.admin_set_moderator_events('00000000-0000-0000-0000-000000000003',array[c]);
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if public.my_edition_context(c) is not null then raise exception 'Nonmember sees team';end if;
 if public.my_app_context()->'event_ids' is distinct from jsonb_build_array(c) then raise exception 'Moderator context mismatch';end if;
 if public.admin_panel_snapshot(c,current_date,'scores') is null then raise exception 'Moderator access missing';end if;
 begin perform public.admin_panel_snapshot('10000000-0000-0000-0000-000000000099',current_date,'rules');raise exception 'Cross-event metadata exposed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
reset role;
set local role anon;
do $$begin
 if has_function_privilege('anon','public.my_app_context()','EXECUTE') or has_function_privilege('anon','public.my_edition_context(uuid)','EXECUTE') or has_function_privilege('anon','public.admin_panel_snapshot(uuid,date,text)','EXECUTE') then raise exception 'Anonymous RPC access';end if;
end$$;
rollback;
