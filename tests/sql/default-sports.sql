begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.sports',public.admin_create_edition('Sports CI',current_date-1,current_date+7,'')::text,true);
do $$declare c uuid:=current_setting('test.sports')::uuid;copyid uuid;begin
 if (select count(*) from public.rules where challenge_id=c)<>21 then raise exception 'Expected 21 default categories';end if;
 if (select count(*) from public.rules r join (values ('Aviron',6),('Escalade',6),('Étirements',12),('Yoga',12),('Entraînement en circuit',3),('Musculation',6),('Patinage',6),('Ski',6)) v(label,rate) on r.label=v.label and r.units_per_point=v.rate where r.challenge_id=c and r.unit='min' and r.full_rate_limit is null)<>8 then raise exception 'Missing or incorrect new defaults';end if;
 if (select count(*) from public.rules where challenge_id='10000000-0000-0000-0000-000000000001')<>1 then raise exception 'Existing edition changed';end if;
 copyid:=(public.admin_action('duplicate',jsonb_build_object('challenge_id',c,'name','Copie sports','starts_on',current_date-1,'ends_on',current_date+7))->>'id')::uuid;
 if (select count(*) from public.rules where challenge_id=copyid)<>21 then raise exception 'Duplicate defaults incorrect';end if;
end$$;
rollback;
