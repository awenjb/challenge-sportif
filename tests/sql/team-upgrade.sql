begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select set_config('test.team_c','10000000-0000-0000-0000-000000000001',true);
select public.set_my_team_emblem(current_setting('test.team_c')::uuid,'mountain:sapphire');
do $$declare c uuid:=current_setting('test.team_c')::uuid;j jsonb;begin
 if public.my_edition_context(c)->'team'->>'emblem'<>'mountain:sapphire' then raise exception 'Emblem not saved';end if;
 j:=public.my_team_details(c,current_date);
 if (j->>'activity_count')::int<1 or jsonb_array_length(j->'weekly_totals')<1 or (j->>'points')::numeric<>20 then raise exception 'Team metrics invalid: %',j;end if;
 if (select coalesce(sum((w->>'sport_points')::numeric+(w->>'bonus_points')::numeric),0) from jsonb_array_elements(j->'weekly_totals') w)<>(select sum((m->>'points')::numeric) from jsonb_array_elements(j->'members') m) then raise exception 'Weekly team totals mismatch';end if;
 begin perform public.set_my_team_emblem(c,'bad:fake');raise exception 'Invalid emblem accepted' using errcode='P0002';exception when check_violation then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:=current_setting('test.team_c')::uuid;begin
 if public.my_team_details(c,current_date) is not null then raise exception 'Other team data exposed';end if;
 begin perform public.set_my_team_emblem(c,'star:gold');raise exception 'Other team edit accepted' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.enroll(current_setting('test.team_c')::uuid);
select public.join_team(current_setting('test.team_c')::uuid,'team1');
select public.set_my_team_emblem(current_setting('test.team_c')::uuid,'droplet:ruby');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.my_edition_context(current_setting('test.team_c')::uuid)->'team'->>'emblem'<>'droplet:ruby' then raise exception 'Shared emblem mismatch';end if;
end$$;
rollback;
