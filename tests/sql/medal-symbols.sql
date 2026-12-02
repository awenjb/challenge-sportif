begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_success('10000000-0000-0000-0000-000000000001',null,k||':'||f,'','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once',k||':'||f)
from unnest(array['droplet','flame-double','waves','snowflake','sunrise','moon','hourglass','infinity','footprints','trend-up','handshake','battery']) k cross join unnest(array['neutral','bronze','silver','gold','sapphire','ruby','emerald','amethyst','rose-quartz']) f;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.participant_profile('10000000-0000-0000-0000-000000000001',auth.uid(),current_date,0);
 if (select count(distinct h->>'icon') from jsonb_array_elements(j->'honors') h where split_part(h->>'icon',':',1) in ('droplet','flame-double','waves','snowflake','sunrise','moon','hourglass','infinity','footprints','trend-up','handshake','battery'))<>108 then raise exception 'New symbols missing';end if;
end$$;
rollback;
