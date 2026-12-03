begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid;other uuid;q uuid;a uuid;b uuid;tok uuid;begin
 c:=public.admin_create_from_template('multisport','Bonus CI',current_date,current_date+29,'','original','','trophy:neutral','public',true,true,true,null,'sum');
 other:=public.admin_create_from_template('blank','Autre CI',current_date,current_date+29,'','original','','trophy:neutral','public',true,true,true,null,'sum');
 q:=public.admin_create_bonus(c,'QR CI','',10,current_date,current_date+1);
 select token into tok from public.bonus_events where id=q;
 insert into public.memberships(challenge_id,user_id) values(c,'00000000-0000-0000-0000-000000000002');
 insert into public.bonus_claims(event_id,challenge_id,user_id,activity_date,points) values(q,c,'00000000-0000-0000-0000-000000000002',current_date,10);
 perform public.admin_edit_qr_bonus(c,q,'QR modifié','texte',20,current_date,current_date+3);
 if not exists(select 1 from public.bonus_events where id=q and token=tok and points=20) or not exists(select 1 from public.bonus_claims where event_id=q and points=10) then raise exception 'QR edit changed historic claims or token';end if;
 begin perform public.admin_delete_bonus_definition(other,q,'qr');raise exception 'Cross event delete accepted' using errcode='P0002';exception when raise_exception then null;end;
 perform public.admin_delete_bonus_definition(c,q,'qr');
 if exists(select 1 from public.bonus_claims where event_id=q) or exists(select 1 from public.bonus_events where id=q) then raise exception 'QR deletion incomplete';end if;
 a:=public.admin_create_automatic_bonus(c,'Auto CI',null,0,5,current_date,current_date+3,array[1,2,3,4,5,6,7]::smallint[],'once');
 perform public.admin_edit_automatic_bonus(c,a,'Auto modifié','weekly_days',null,0,3,12,current_date,current_date+7,array[1]::smallint[],'daily','{}'::uuid[],false,false);
 if not exists(select 1 from public.automatic_bonuses where id=a and criterion='weekly_days' and threshold=3 and points=12) then raise exception 'Automatic edit failed';end if;
 perform public.admin_delete_bonus_definition(c,a,'automatic');
 if exists(select 1 from public.automatic_bonuses where id=a) then raise exception 'Automatic deletion failed';end if;
 select id into b from public.collective_bonuses where challenge_id=c limit 1;
 perform public.admin_delete_bonus_definition(c,b,'collective');
 if exists(select 1 from public.collective_bonuses where id=b) then raise exception 'Collective deletion failed';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
 begin perform public.admin_delete_bonus_definition(c,q,'qr');raise exception 'Participant delete accepted' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;

-- Published fixture: actual scores, warmed ranking cache, moderator permissions.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.bm_qr',public.admin_create_bonus('10000000-0000-0000-0000-000000000001','QR suppression CI','',15,current_date-1,current_date+1)::text,true);
select set_config('test.bm_token',(select e->>'token' from jsonb_array_elements(public.admin_bonus_list('10000000-0000-0000-0000-000000000001')) e where e->>'id'=current_setting('test.bm_qr')),true);
select set_config('test.bm_auto',public.admin_create_automatic_bonus('10000000-0000-0000-0000-000000000001','Auto suppression CI',null,0,5,current_date-1,current_date+1,array[1,2,3,4,5,6,7]::smallint[],'once')::text,true);
select public.admin_set_event_moderator('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003',true,false,false,false,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 begin perform public.admin_automatic_bonus_list(c);raise exception 'Moderator read allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_delete_bonus_definition(c,current_setting('test.bm_qr')::uuid,'qr');raise exception 'Moderator delete allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_edit_qr_bonus(c,current_setting('test.bm_qr')::uuid,'Interdit','',20,current_date-1,current_date+1);raise exception 'Moderator edit allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.claim_bonus(current_setting('test.bm_token')::uuid);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (select (x->>'points')::numeric from jsonb_array_elements(public.ranking_bundle(c,current_date)->'individual') x where x->>'id'=auth.uid()::text) is distinct from 40::numeric then raise exception 'Initial score incorrect';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_event_moderator('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003',true,true,false,false,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';a uuid:=current_setting('test.bm_auto')::uuid;begin
 perform public.admin_edit_automatic_bonus(c,a,'Auto modifié','activity',null,0,1,12,current_date-1,current_date+1,array[1,2,3,4,5,6,7]::smallint[],'once','{}'::uuid[],false,false);
 if not exists(select 1 from jsonb_array_elements(public.admin_automatic_bonus_list(c)) x where x->>'id'=a::text and (x->>'points')::numeric=12) then raise exception 'Moderator edit not reflected';end if;
 perform public.admin_delete_bonus_definition(c,current_setting('test.bm_qr')::uuid,'qr');
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (select (x->>'points')::numeric from jsonb_array_elements(public.ranking_bundle(c,current_date)->'individual') x where x->>'id'=auth.uid()::text) is distinct from 32::numeric then raise exception 'Score not refreshed after edit/delete';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_delete_bonus_definition('10000000-0000-0000-0000-000000000001',current_setting('test.bm_auto')::uuid,'automatic');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (select (x->>'points')::numeric from jsonb_array_elements(public.ranking_bundle(c,current_date)->'individual') x where x->>'id'=auth.uid()::text) is distinct from 20::numeric then raise exception 'Deleted bonus still counted';end if;
end$$;
rollback;
