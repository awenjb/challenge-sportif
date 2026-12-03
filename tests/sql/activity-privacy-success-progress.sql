begin;
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000973','Confidentialité CI',current_date-7,current_date+7,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,sort_order) values('20000000-0000-0000-0000-000000000973','10000000-0000-0000-0000-000000000973','Course','km',1,1);
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000973','10000000-0000-0000-0000-000000000973','Équipe CI','a973b973');
insert into public.memberships(challenge_id,user_id,team_id) values
 ('10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000973'),
 ('10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000003',null);
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values('40000000-0000-0000-0000-000000000973','10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000973',(now() at time zone 'America/Toronto')::date,4);
insert into public.event_successes(id,challenge_id,title,scope,criterion,threshold,starts_on,ends_on,frequency) values
 ('50000000-0000-0000-0000-000000000973','10000000-0000-0000-0000-000000000973','Première activité CI','personal','activity_count',1,current_date-7,current_date+7,'once'),
 ('50000000-0000-0000-0000-000000000974','10000000-0000-0000-0000-000000000973','Deux activités CI','personal','activity_count',2,current_date-7,current_date+7,'once'),
 ('50000000-0000-0000-0000-000000000975','10000000-0000-0000-0000-000000000973','Trois membres CI','team','team_size',3,current_date-7,current_date+7,'once');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000973'; j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if j->>'activity_visibility' is distinct from 'all' then raise exception 'Default visibility failed %',j;end if;
 if public.set_my_activity_visibility('private') is distinct from 'private' then raise exception 'Private setting failed';end if;
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if j->>'activity_visibility' is distinct from 'private' or j->>'can_view_activities' is distinct from 'true' or jsonb_array_length(j->'rows') is distinct from 1 or (j->'success_progress'->'50000000-0000-0000-0000-000000000974'->>'value')::numeric is distinct from 1::numeric then raise exception 'Own history or exact success progress failed %',j;end if;
 if (j->'success_progress'->'50000000-0000-0000-0000-000000000975'->>'target')::numeric is distinct from 3::numeric or (j->'success_progress'->'50000000-0000-0000-0000-000000000975'->>'value')::numeric is distinct from 1::numeric then raise exception 'Team size progress failed %',j;end if;
 if public.export_my_data()->'account'->>'activity_visibility' is distinct from 'private' then raise exception 'Preference missing from export';end if;
 begin perform public.set_my_activity_visibility('invalid');raise exception 'Invalid visibility accepted' using errcode='P0002';exception when others then if sqlstate='P0002' then raise;end if;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000973'; u uuid:='00000000-0000-0000-0000-000000000002'; j jsonb; f jsonb;begin
 j:=public.participant_profile(c,u,current_date,0);
 if j->>'can_view_activities' is distinct from 'false' or j->'rows' is distinct from '[]'::jsonb or j->'statistics' is distinct from 'null'::jsonb or jsonb_array_length(j->'honors') is distinct from 1 or j ? 'activity_visibility' or j ? 'success_progress' then raise exception 'Private profile or public award failed %',j;end if;
 f:=public.event_feed_page(c,'all',null,null,30);
 if exists(select 1 from jsonb_array_elements(f->'rows') e where e->>'kind'='activity' and e->>'user_id'=u::text) then raise exception 'Private feed activity exposed';end if;
 if not exists(select 1 from jsonb_array_elements(f->'rows') e where e->>'kind'='honor' and e->>'user_id'=u::text) then raise exception 'Public honor missing';end if;
 begin perform public.set_feed_reaction(c,'activity:40000000-0000-0000-0000-000000000973','clap');raise exception 'Private reaction accepted' using errcode='P0002';exception when others then if sqlstate='P0002' then raise;end if;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('team');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.participant_profile('10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000002',current_date,0)->>'can_view_activities' is distinct from 'false' then raise exception 'Team setting leaked outside team';end if;
end$$;
reset role;
update public.memberships set team_id='30000000-0000-0000-0000-000000000973' where challenge_id='10000000-0000-0000-0000-000000000973' and user_id='00000000-0000-0000-0000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.participant_profile('10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000002',current_date,0)->>'can_view_activities' is distinct from 'true' then raise exception 'Team member cannot see team-only activities';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('private');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000973'; u uuid:='00000000-0000-0000-0000-000000000002'; j jsonb;begin
 j:=public.my_team_details(c,current_date);
 if not exists(select 1 from jsonb_array_elements(j->'members') m where m->>'id'=u::text and m->>'activity_hidden'='true' and m->'activities'='[]'::jsonb) then raise exception 'Team view disclosed private activities %',j;end if;
 if exists(select 1 from jsonb_array_elements(public.my_team_timeline(c)->'members') m where m->>'id'=u::text) then raise exception 'Private timeline exposed';end if;
 if exists(select 1 from jsonb_array_elements(public.my_dashboard_summary(c,current_date)->'activity_feed') e where e->>'kind'='activity' and e->>'user_id'=u::text) then raise exception 'Quick feed leaked';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_activity_visibility('all');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.participant_profile('10000000-0000-0000-0000-000000000973','00000000-0000-0000-0000-000000000002',current_date,0)->>'can_view_activities' is distinct from 'true' then raise exception 'Public setting not restored';end if;
end$$;
reset role;
rollback;
