begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.defaults',public.admin_create_edition('Aviron km CI',current_date-1,current_date+7,'')::text,true);
do $$declare c uuid:=current_setting('test.defaults')::uuid;begin
 if (select count(*) from public.rules where challenge_id=c)<>21 then raise exception 'Expected 21 defaults';end if;
 if (select count(*) from public.rules r join (values ('Escalade',8),('Étirements',12),('Yoga',12),('Entraînement en circuit',6),('Musculation',8),('Patinage',8),('Ski',8),('Intensité faible',12),('Intensité modérée',8),('Intensité élevée',6)) v(label,rate) on r.label=v.label and r.units_per_point=v.rate where r.challenge_id=c and r.unit='min' and r.full_rate_limit=300 and r.excess_rate=0)<>10 then raise exception 'Default timed sport rates or thresholds wrong';end if;
 if not exists(select 1 from public.rules where challenge_id=c and label='Aviron' and unit='km' and units_per_point=2 and full_rate_limit=100 and excess_rate=0) then raise exception 'Rowing distance defaults wrong';end if;
 if (select array_agg(label order by sort_order) from public.rules where challenge_id=c and sort_order>=19) is distinct from array['Intensité faible','Intensité modérée','Intensité élevée']::text[] then raise exception 'Intensity order wrong';end if;
 if (select count(*) from public.rules where challenge_id='10000000-0000-0000-0000-000000000001')<>1 then raise exception 'Existing edition changed';end if;
end$$;
rollback;
