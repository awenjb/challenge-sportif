begin;
-- Other team with private invitation, ordinary bonus and collective award.
insert into public.teams(id,challenge_id,name,invite_code,emblem) values('30000000-0000-0000-0000-000000000959','10000000-0000-0000-0000-000000000001','Équipe profil','private959','mountain:sapphire');
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000959');
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,30);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';t uuid:='30000000-0000-0000-0000-000000000959';d date:=(now() at time zone 'America/Toronto')::date;j jsonb;own jsonb;begin
 j:=public.team_profile(c,t,d);
 if j is null or j->>'name'<>'Équipe profil' or j->>'emblem'<>'mountain:sapphire' or (j->>'points')::numeric<>10 or (j->>'activity_count')::int<>1 then raise exception 'Other team profile invalid: %',j;end if;
 if jsonb_array_length(j->'members')<>1 or j->'members'->0->>'id'<>'00000000-0000-0000-0000-000000000003' then raise exception 'Wrong roster';end if;
 if j ? 'invite_code' or j ? 'bonus_progress' or j ? 'collective_bonuses' or j->'members'->0 ? 'activities' or j->'members'->0 ? 'bonus_rows' or j::text like '%private959%' then raise exception 'Private data leaked: %',j;end if;
 if (select sum((w->>'sport_points')::numeric+(w->>'bonus_points')::numeric) from jsonb_array_elements(j->'weekly_totals') w)<>10 then raise exception 'Weekly totals mismatch';end if;
 own:=public.team_profile(c,'30000000-0000-0000-0000-000000000001',d);
 if (own->>'points')::numeric is distinct from (public.my_team_details(c,d)->>'points')::numeric then raise exception 'Own score mismatch';end if;
 if public.team_profile('10000000-0000-0000-0000-000000000999',t,d) is not null then raise exception 'Cross-edition leak';end if;
end$$;
reset role;
insert into auth.users(id,email,raw_user_meta_data) values('00000000-0000-0000-0000-000000000959','outside959@example.test','{"display_name":"Extérieur"}');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000959',true);
do $$begin if public.team_profile('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000959',current_date) is not null then raise exception 'Nonparticipant access';end if;end$$;
reset role;
set local role anon;
do $$begin begin perform public.team_profile('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000959',current_date);raise exception 'Anonymous RPC exposed' using errcode='P0002';exception when insufficient_privilege then null;end;end$$;
rollback;
