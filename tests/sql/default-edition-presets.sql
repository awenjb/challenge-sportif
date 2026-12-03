begin;
select set_config('test.defaults_today',(now() at time zone 'America/Toronto')::date::text,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.default_c',public.admin_create_edition_v2('Défauts 0.8.2',current_setting('test.defaults_today')::date-30,current_setting('test.defaults_today')::date+7,'',true,true,true)::text,true);
select set_config('test.blank_c',public.admin_create_edition_v2('Sans défauts',current_date,current_date+1,'',false,false,false)::text,true);
do $$declare c uuid:=current_setting('test.default_c')::uuid;b uuid:=current_setting('test.blank_c')::uuid;j jsonb;begin
 j:=public.admin_successes(c);
 if (select count(*) from public.rules where challenge_id=c)<>21 or jsonb_array_length(j)<>22 then raise exception 'Default counts wrong: %',j;end if;
 if (select count(*) from jsonb_array_elements(j) e where e->>'scope'='personal')<>16 then raise exception 'Personal defaults missing';end if;
 if (select count(*) from jsonb_array_elements(j) e where e->>'scope'='team')<>6 then raise exception 'Team defaults missing';end if;
 if exists(select 1 from public.rules where challenge_id=b) or jsonb_array_length(public.admin_successes(b))<>0 then raise exception 'Blank option ignored';end if;
 if not exists(select 1 from jsonb_array_elements(j) e where e->>'title'='Plus on est de fous, plus on rit!') then raise exception 'Missing team title';end if;
 if not exists(select 1 from jsonb_array_elements(j) e where e->>'title'='Coureur du dimanche' and e->'weekdays'='[7]'::jsonb and e->>'frequency'='weekly') then raise exception 'Sunday config incorrect';end if;
end$$;
select public.admin_set_status(current_setting('test.default_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.default_c')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.default_c')::uuid,auth.uid(),r.id,current_setting('test.defaults_today')::date,3 from public.rules r cross join generate_series(1,2) where r.challenge_id=current_setting('test.default_c')::uuid and r.label='Marche';
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.default_c')::uuid,auth.uid(),r.id,current_setting('test.defaults_today')::date,10 from public.rules r where r.challenge_id=current_setting('test.default_c')::uuid and r.label in ('Course','Vélo');
do $$declare j jsonb:=public.participant_profile(current_setting('test.default_c')::uuid,auth.uid(),current_setting('test.defaults_today')::date,0);begin
 if exists(select 1 from jsonb_array_elements(j->'honors') e where e->>'label' in ('Marche ou crève','Triathlète','Ça rame!')) then raise exception 'Premature award: %',j;end if;
end$$;
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.default_c')::uuid,auth.uid(),r.id,current_setting('test.defaults_today')::date,case when r.label='Marche' then 5 when r.label='Aviron' then 1 else 250 end from public.rules r where r.challenge_id=current_setting('test.default_c')::uuid and r.label in ('Marche','Natation','Aviron');
do $$declare j jsonb:=public.participant_profile(current_setting('test.default_c')::uuid,auth.uid(),current_setting('test.defaults_today')::date,0);begin
 if (select count(*) from jsonb_array_elements(j->'honors') e where e->>'label' in ('Marche ou crève','Triathlète','Ça rame!'))<>3 then raise exception 'New criteria failed: %',j;end if;
 begin perform public.admin_create_edition_v2('Forbidden',current_date,current_date+1,'',true,true,true);raise exception 'Non-admin creation' using errcode='P0002';exception when raise_exception then null;end;
end$$;
rollback;
