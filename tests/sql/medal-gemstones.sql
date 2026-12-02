begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_success('10000000-0000-0000-0000-000000000001',null,v,'','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:'||v)
from unnest(array['sapphire','ruby','emerald','amethyst','rose-quartz']) v;
do $$begin
 begin perform public.admin_save_success('10000000-0000-0000-0000-000000000001',null,'Invalid','','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','trophy:purple');raise exception 'Unexpected finish accepted' using errcode='P0002';exception when check_violation then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.participant_profile('10000000-0000-0000-0000-000000000001',auth.uid(),current_date,0);
 if (select count(distinct h->>'icon') from jsonb_array_elements(j->'honors') h where h->>'icon' in ('sport-bike:sapphire','sport-bike:ruby','sport-bike:emerald','sport-bike:amethyst','sport-bike:rose-quartz'))<>5 then raise exception 'Gemstone honors missing: %',j;end if;
end$$;
rollback;
