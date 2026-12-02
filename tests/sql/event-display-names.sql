begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.second_name_event',public.admin_create_edition('Deuxième événement',current_date-7,current_date+7,'')::text,true);
select public.admin_set_status(current_setting('test.second_name_event')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare a uuid:='10000000-0000-0000-0000-000000000001';b uuid:=current_setting('test.second_name_event')::uuid;begin
 perform public.enroll(b);
 if public.my_edition_context(a)->'member'->>'display_name' is distinct from 'Cycliste' then raise exception 'Default name mismatch';end if;
 perform public.ranking_bundle(a,current_date);
 if public.rename_my_event_profile(a,'Vélo A') is distinct from 'Vélo A' then raise exception 'Rename mismatch';end if;
 if public.my_edition_context(b)->'member'->>'display_name' is distinct from 'Cycliste' then raise exception 'Name leaks between editions';end if;
 if public.my_app_context()->'profile'->>'display_name' is distinct from 'Cycliste' then raise exception 'Account name changed';end if;
 if public.participant_profile(a,auth.uid(),current_date,0)->>'name' is distinct from 'Vélo A' then raise exception 'Profile name mismatch';end if;
 if public.ranking_bundle(a,current_date)->'individual'->0->>'name' is distinct from 'Vélo A' then raise exception 'Cached ranking name mismatch';end if;
 if public.my_team_details(a,current_date)->'members'->0->>'name' is distinct from 'Vélo A' then raise exception 'Team name mismatch';end if;
 if public.my_team_timeline(a)->'members'->0->>'name' is distinct from 'Vélo A' then raise exception 'Timeline name mismatch';end if;
 perform public.rename_my_profile('Nouveau compte');
 if public.my_edition_context(a)->'member'->>'display_name' is distinct from 'Vélo A' or public.my_edition_context(b)->'member'->>'display_name' is distinct from 'Nouveau compte' then raise exception 'Fallback mismatch';end if;
 if not exists(select 1 from jsonb_array_elements(public.export_my_data()->'memberships') m where m->>'challenge_id'=a::text and m->>'custom_display_name'='Vélo A') then raise exception 'Export missing alias';end if;
 begin perform public.rename_my_event_profile(a,'   ');raise exception 'Invalid name accepted' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare a uuid:='10000000-0000-0000-0000-000000000001';begin
 begin perform public.rename_my_event_profile(a,'Intrus');raise exception 'Nonmember rename allowed' using errcode='P0002';exception when raise_exception then null;end;
 perform public.enroll(a);perform public.join_team(a,'team1');
 if not exists(select 1 from jsonb_array_elements(public.my_team_peers(a)) p where p->>'name'='Vélo A') then raise exception 'Peer alias missing';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare a uuid:='10000000-0000-0000-0000-000000000001';begin
 if public.admin_activities(a,0,null)->'rows'->0->>'display_name' is distinct from 'Vélo A' or public.admin_activities_export_page(a,0)->'rows'->0->>'display_name' is distinct from 'Vélo A' then raise exception 'Activity alias missing';end if;
 if not exists(select 1 from jsonb_array_elements(public.admin_panel_snapshot(a,current_date,'scores')->'members') m where m->>'display_name'='Vélo A') then raise exception 'Admin alias missing';end if;
 if public.admin_accounts('rider@example.test',0)->'rows'->0->>'display_name' is distinct from 'Nouveau compte' then raise exception 'Account admin name changed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare a uuid:='10000000-0000-0000-0000-000000000001';begin
 if public.rename_my_event_profile(a,null) is distinct from 'Nouveau compte' then raise exception 'Reset failed';end if;
 if public.participant_profile(a,auth.uid(),current_date,0)->>'custom_name' is distinct from 'false' then raise exception 'Override not cleared';end if;
end$$;
rollback;
