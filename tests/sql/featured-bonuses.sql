begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.feature_c',public.admin_create_edition('Événements CI',current_date-14,current_date+14,'')::text,true);
select public.admin_set_group_bonus(current_setting('test.feature_c')::uuid,10,2);
select set_config('test.feature_q',public.admin_create_bonus(current_setting('test.feature_c')::uuid,'Sortie à venir','Rendez-vous au parc',15,current_date+3,current_date+4)::text,true);
select set_config('test.feature_auto',public.admin_create_automatic_bonus(current_setting('test.feature_c')::uuid,'Week-end',null,0,5,current_date-14,current_date+14,array[6,7]::smallint[],'daily')::text,true);
select set_config('test.feature_expired',public.admin_create_bonus(current_setting('test.feature_c')::uuid,'Passé','',2,current_date-10,current_date-5)::text,true);
select set_config('test.feature_token',(select x->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.feature_c')::uuid)) x where x->>'id'=current_setting('test.feature_q')),true);
select public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'qr',current_setting('test.feature_q')::uuid,true);
select public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'qr',current_setting('test.feature_expired')::uuid,true);
select public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'automatic',current_setting('test.feature_auto')::uuid,true);
select public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'group',current_setting('test.feature_c')::uuid,true);
do $$declare j jsonb;begin
 j:=public.featured_bonuses(current_setting('test.feature_c')::uuid);
 if jsonb_array_length(j)<>3 then raise exception 'Admin feature feed mismatch: %',j;end if;
 if j::text like '%'||current_setting('test.feature_token')||'%' or j::text like '%"token"%' then raise exception 'Token leaked';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.featured_bonuses(current_setting('test.feature_c')::uuid) is distinct from '[]'::jsonb then raise exception 'Draft leaked';end if;
 begin perform public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'group',current_setting('test.feature_c')::uuid,false);raise exception 'Unauthorized feature change' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 begin perform public.admin_set_bonus_featured('10000000-0000-0000-0000-000000000001','qr',current_setting('test.feature_q')::uuid,true);raise exception 'Cross-edition promotion allowed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.admin_set_status(current_setting('test.feature_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.feature_c')::uuid);
do $$declare c uuid:=current_setting('test.feature_c')::uuid; j jsonb;begin
 j:=public.my_dashboard_summary(c,current_date);
 if jsonb_array_length(j->'featured_bonuses')<>3 then raise exception 'Dashboard features wrong: %',j;end if;
 if (j->>'quota_count')::int<>0 then raise exception 'Promoting bonus altered score';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_bonus_enabled(current_setting('test.feature_q')::uuid,false);
select public.admin_set_bonus_featured(current_setting('test.feature_c')::uuid,'group',current_setting('test.feature_c')::uuid,false);
do $$begin
 if jsonb_array_length(public.featured_bonuses(current_setting('test.feature_c')::uuid))<>1 then raise exception 'Disabled/unfeatured bonus not removed';end if;
end$$;
select public.admin_set_status(current_setting('test.feature_c')::uuid,'closed');
do $$begin
 if public.featured_bonuses(current_setting('test.feature_c')::uuid) is distinct from '[]'::jsonb then raise exception 'Closed edition events leaked';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.featured_bonuses(current_setting('test.feature_c')::uuid);raise exception 'Anonymous feed access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
