begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.stats_c',public.admin_create_edition('Best friend CI',current_date-21,current_date+7,'')::text,true);
select public.admin_configure_group_bonus(current_setting('test.stats_c')::uuid,10,1,2);
select set_config('test.stats_auto',public.admin_create_automatic_bonus(current_setting('test.stats_c')::uuid,'Stats auto',null,0,5,current_date-21,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'daily')::text,true);
select public.admin_set_status(current_setting('test.stats_c')::uuid,'published');
select set_config('test.stats_r',(select id::text from public.rules where challenge_id=current_setting('test.stats_c')::uuid and label='Marche'),true);
select set_config('test.stats_day',(date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-7)::text,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.stats_c')::uuid);
select public.create_team(current_setting('test.stats_c')::uuid,'Stats équipe');
select set_config('test.stats_code',(select invite_code from public.my_team(current_setting('test.stats_c')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.stats_c')::uuid);
select public.join_team(current_setting('test.stats_c')::uuid,current_setting('test.stats_code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.stats_c')::uuid,auth.uid(),current_setting('test.stats_r')::uuid,current_setting('test.stats_day')::date+d,2,array['00000000-0000-0000-0000-000000000002'::uuid]
from (select 0 d from generate_series(1,60) union all select 1 union all select 2) t;
do $$declare c uuid:=current_setting('test.stats_c')::uuid;j jsonb;st jsonb;next_page jsonb; empty_profile jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);st:=j->'statistics';
 if j->'best_friend' is distinct from jsonb_build_object('name','Cycliste','activities',62) then raise exception 'Best friend must count all declared group activities, not just the first page or awarded bonuses: %',j->'best_friend';end if;
 if jsonb_array_length(j->'rows')<>50 or (j->>'total')::int<>62 then raise exception 'Profile page size wrong';end if;
 if jsonb_array_length(st->'days')<>3 or (select sum((d->>'activities')::int) from jsonb_array_elements(st->'days') d)<>62 then raise exception 'Statistics limited to displayed page: %',st;end if;
 if (select sum((d->>'sport_points')::numeric+(d->>'bonus_points')::numeric) from jsonb_array_elements(st->'days') d) is distinct from (j->>'points')::numeric then raise exception 'Daily points mismatch';end if;
 if (select sum((d->>'bonus_points')::numeric) from jsonb_array_elements(st->'days') d) is distinct from 35::numeric then raise exception 'Group or automatic bonus mismatch';end if;
 if (st->'sports'->0->>'quantity')::numeric<>124 or (st->'sports'->0->>'points')::numeric is distinct from (j->>'sport_total')::numeric then raise exception 'Sport totals mismatch';end if;
 if (j->>'weekly_points')::numeric<>0 then raise exception 'Current week should be empty';end if;
 if (public.participant_profile(c,auth.uid(),current_setting('test.stats_day')::date+2,0)->>'weekly_points')::numeric is distinct from (j->>'points')::numeric then raise exception 'Selected week points differ from total';end if;
 next_page:=public.participant_profile(c,auth.uid(),current_date,50);
 if next_page->'statistics' is distinct from 'null'::jsonb or jsonb_array_length(next_page->'rows')<>12 then raise exception 'Statistics repeated on later page';end if;
 if next_page->'best_friend' is distinct from j->'best_friend' then raise exception 'Best friend changed between pages';end if;
 empty_profile:=public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0);
 if empty_profile->'best_friend' is distinct from 'null'::jsonb then raise exception 'Undeclared group activity counted as own';end if;
 if empty_profile->'statistics'->'days' is distinct from '[]'::jsonb then raise exception 'Empty profile statistics wrong';end if;
 if (empty_profile->>'points')::numeric<>0 or (empty_profile->>'weekly_points')::numeric<>0 then raise exception 'Empty profile points wrong';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.participant_profile(current_setting('test.stats_c')::uuid,'00000000-0000-0000-0000-000000000003',current_date,0);raise exception 'Anonymous stats access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
