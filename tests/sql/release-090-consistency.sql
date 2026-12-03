begin;
insert into public.challenges(id,name,starts_on,ends_on,status,registration_open) values('10000000-0000-0000-0000-000000000990','Inscriptions fermées CI',current_date-7,current_date+7,'published',false);
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000990','10000000-0000-0000-0000-000000000990','Équipe CI','f123456789abcdef0123456789abcdef');
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000990','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000990');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.team_invitation_preview('10000000-0000-0000-0000-000000000990','f123456789abcdef0123456789abcdef') is not null then raise exception 'Registration closed invitation preview';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb:=public.export_my_data();begin
 if public.team_invitation_preview('10000000-0000-0000-0000-000000000990','f123456789abcdef0123456789abcdef') is null then raise exception 'Existing member cannot view invitation';end if;
 if j->>'format_version' is distinct from '5' or not (j ? 'successes' and j ? 'reactions') then raise exception 'Incomplete export';end if;
 if not exists(select 1 from jsonb_array_elements(j->'activities') a where a ? 'submitted_at') then raise exception 'Submission timestamp absent from export';end if;
end$$;
reset role;
rollback;
-- The team progress toggle hides progress from other teams, not the team's own achieved reward.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_create_progress_bonus('10000000-0000-0000-0000-000000000001','Récompense équipe CI','team_points',1,10,current_date-14,current_date+7,'once',false,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
-- A team-points reward requires at least two members who each reach the threshold.
select public.join_team('10000000-0000-0000-0000-000000000001','team1');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
 values('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,6);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
do $$begin
 if exists(select 1 from jsonb_array_elements(public.event_feed_page('10000000-0000-0000-0000-000000000001','success')->'rows') r where r->>'label'='Récompense équipe CI') then raise exception 'Hidden other-team reward exposed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';eid text;begin
 select r->>'id' into eid from jsonb_array_elements(public.event_feed_page(c,'team')->'rows') r where r->>'label'='Récompense équipe CI';
 if eid is null then raise exception 'Own team reward missing';end if;
 if public.set_feed_reaction(c,eid,'clap')->>'mine' is distinct from 'clap' then raise exception 'Team reward reaction failed';end if;
end$$;
reset role;
rollback;
