begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.original',public.admin_create_edition('Duplication CI',current_date-10,current_date+10,'')::text,true);
select public.admin_configure_group_bonus(current_setting('test.original')::uuid,15,4,3);
select set_config('test.copy',public.admin_action('duplicate',jsonb_build_object(
 'challenge_id',current_setting('test.original'),'name','Copie CI','starts_on',current_date-10,'ends_on',current_date+10
))->>'id',true);
do $$declare c uuid:=current_setting('test.copy')::uuid;begin
 if not exists(select 1 from public.challenges where id=c and status='draft' and group_bonus_points=15 and group_bonus_min_members=4 and group_bonus_weekly_limit=3) then
   raise exception 'Duplicated group configuration mismatch';
 end if;
end$$;
select public.admin_set_status(current_setting('test.copy')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.copy')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.copy')::uuid,auth.uid(),r.id,(now() at time zone 'America/Toronto')::date,2
from public.rules r cross join generate_series(1,65) where r.challenge_id=current_setting('test.copy')::uuid and r.label='Marche';
do $$declare c uuid:=current_setting('test.copy')::uuid; first_page jsonb; next_page jsonb; changed jsonb;begin
 first_page:=public.participant_profile(c,auth.uid(),current_date,0);
 next_page:=public.participant_profile(c,auth.uid(),current_date,50);
 if jsonb_array_length(first_page->'rows')<>50 or jsonb_array_length(next_page->'rows')<>15 or (first_page->>'total')::int<>65 then raise exception 'Pagination mismatch';end if;
 if first_page->>'history_version' is null or first_page->>'history_version' is distinct from next_page->>'history_version' then raise exception 'Unstable history version';end if;
 if exists(select 1 from jsonb_array_elements(first_page->'rows') a join jsonb_array_elements(next_page->'rows') b on a->>'id'=b->>'id') then raise exception 'Overlapping pages';end if;
 update public.activities set quantity=3 where id=(first_page->'rows'->0->>'id')::uuid;
 changed:=public.participant_profile(c,auth.uid(),current_date,50);
 if changed->>'history_version' is not distinct from next_page->>'history_version' then raise exception 'Activity edit not detected';end if;
end$$;
rollback;
