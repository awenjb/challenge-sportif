begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.group_c',public.admin_create_edition('Fréquence groupe CI',current_date-28,current_date+7,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.group_c')::uuid,10,1);
select public.admin_set_status(current_setting('test.group_c')::uuid,'published');
select set_config('test.group_r',(select id::text from public.rules where challenge_id=current_setting('test.group_c')::uuid and label='Marche'),true);
select set_config('test.group_day',(date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date-7)::text,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.group_c')::uuid);
select public.create_team(current_setting('test.group_c')::uuid,'Groupe limite');
select set_config('test.group_code',(select invite_code from public.my_team(current_setting('test.group_c')::uuid)),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.group_c')::uuid);
select public.join_team(current_setting('test.group_c')::uuid,current_setting('test.group_code'));
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
select current_setting('test.group_c')::uuid,auth.uid(),current_setting('test.group_r')::uuid,current_setting('test.group_day')::date+d,2,array['00000000-0000-0000-0000-000000000002'::uuid]
from (values (0),(0),(1),(2),(-7),(-6)) dates(d);
do $$declare c uuid:=current_setting('test.group_c')::uuid; d date:=current_setting('test.group_day')::date; j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),d,0);
 if (j->>'bonus_total')::numeric is distinct from 20::numeric then raise exception 'Default group bonus changed: %',j;end if;
 perform public.ranking_bundle(c,d);
 begin perform public.admin_configure_group_bonus(c,10,1,2);raise exception 'Nonadmin configured bonus' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_configure_group_bonus(current_setting('test.group_c')::uuid,10,1,2);
select public.admin_set_bonus_featured(current_setting('test.group_c')::uuid,'group',current_setting('test.group_c')::uuid,true);
do $$declare c uuid:=current_setting('test.group_c')::uuid;d date:=current_setting('test.group_day')::date; j jsonb;begin
 j:=public.participant_profile(c,'00000000-0000-0000-0000-000000000003',d,0);
 if (j->>'bonus_total')::numeric is distinct from 40::numeric or jsonb_array_length(j->'bonus_rows')<>4 then raise exception 'Frequency mismatch: %',j;end if;
 if (public.ranking_bundle(c,d)->'individual'->0->>'points')::numeric is distinct from (j->>'points')::numeric then raise exception 'Cache invalidation failed';end if;
 if (public.featured_bonuses(c)->0->>'weekly_limit')::int is distinct from 2 then raise exception 'Featured frequency mismatch';end if;
 begin perform public.admin_configure_group_bonus(c,20,1,2);raise exception 'Locked points changed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:=current_setting('test.group_c')::uuid;d date:=current_setting('test.group_day')::date; j jsonb;begin
 if jsonb_array_length(public.my_activity_bonus_awards(c))<>4 then raise exception 'Activity tags mismatch';end if;
 select x into j from jsonb_array_elements(public.my_team_details(c,d)->'members') x where x->>'id'=auth.uid()::text;
 if jsonb_array_length(j->'bonus_rows')<>2 or (j->>'group_bonus')::numeric<>20 then raise exception 'Team bonus mismatch: %',j;end if;
 delete from public.activities where challenge_id=c and user_id=auth.uid() and activity_date=d+1;
 if jsonb_array_length(public.my_activity_bonus_awards(c))<>4 then raise exception 'Next eligible day not awarded';end if;
end$$;
rollback;
