begin;
set local role anon;
do $$begin
 if public.get_site_home()->>'title' is null then raise exception 'Public home missing';end if;
 begin perform public.admin_save_site_home('No','','');raise exception 'Expected denial' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_site_home('Titre CI','Texte CI','abcdefghijk');
do $$begin
 if public.get_site_home()->>'youtube_id' is distinct from 'abcdefghijk' then raise exception 'Home save failed';end if;
 begin perform public.admin_save_site_home('Titre','Texte','bad');raise exception 'Expected invalid video' using errcode='P0002';exception when check_violation then null;end;
end$$;
select set_config('test.timeline',public.admin_create_edition('Courbes CI',(now() at time zone 'America/Toronto')::date-21,(now() at time zone 'America/Toronto')::date+7,'')::text,true);
select public.admin_action('save_rule',jsonb_build_object('challenge_id',current_setting('test.timeline')::uuid,'label','Test courbe','unit','km','units_per_point',3,'full_rate_limit',300,'excess_rate',0.5,'second_rate_limit',600,'final_rate',0.25,'weekly_points_cap',155,'rounding','floor'));
select set_config('test.rule',(select id::text from public.rules where challenge_id=current_setting('test.timeline')::uuid and label='Test courbe'),true);
select public.admin_set_status(current_setting('test.timeline')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.timeline')::uuid);
select public.create_team(current_setting('test.timeline')::uuid,'Courbes');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.timeline')::uuid)),true);
-- Two days in one week, then the next Monday: cap resets; partial-week rounding applied.
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
 select current_setting('test.timeline')::uuid,auth.uid(),current_setting('test.rule')::uuid,(date_trunc('week',(now() at time zone 'America/Toronto'))::date-14)+v.day,v.q from (values(0,300),(1,420),(7,60)) v(day,q);
do $$declare j jsonb;c uuid:=current_setting('test.timeline')::uuid;begin
 j:=public.my_team_timeline(c);
 if (j->'members'->0->'points'->0->>'points')::numeric is distinct from 100::numeric or (j->'members'->0->'points'->1->>'points')::numeric is distinct from 155::numeric or (j->'members'->0->'points'->2->>'points')::numeric is distinct from 175::numeric then raise exception 'Timeline tier/cap/week incorrect';end if;
 if (select points from public.leaderboard(c,current_date,false) where name='Coureur') is distinct from 175::numeric then raise exception 'Timeline differs from leaderboard';end if;
 begin perform public.admin_save_site_home('No','','');raise exception 'Expected denial' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin if public.my_team_timeline(current_setting('test.timeline')::uuid) is not null then raise exception 'Other team timeline leaked';end if;end$$;
select public.enroll(current_setting('test.timeline')::uuid);
select public.join_team(current_setting('test.timeline')::uuid,current_setting('test.code'));
do $$declare j jsonb;begin j:=public.my_team_timeline(current_setting('test.timeline')::uuid);if jsonb_array_length(j->'members')<>2 or not exists(select 1 from jsonb_array_elements(j->'members') m where m->>'id'=auth.uid()::text and m->'points'='[]'::jsonb) then raise exception 'Zero member missing';end if;end$$;
rollback;
