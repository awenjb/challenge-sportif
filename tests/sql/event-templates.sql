begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid; t uuid; clone uuid; club uuid; j jsonb;begin
 c:=public.admin_create_from_template('multisport','Multi CI',current_date,current_date+29,'Description','ocean','Devise','trophy:emerald','private',false,false,true,5,'average');
 if (select status from public.challenges where id=c)<>'draft' or (select count(*) from public.rules where challenge_id=c)<>34 then raise exception 'Multisport mismatch';end if;
 perform public.admin_create_bonus(c,'QR CI','test',5,current_date,current_date+1);
 t:=public.admin_save_event_template(c,'Modèle CI','description',null);
 j:=public.admin_event_template_defaults(t);
 if j->>'visual_theme' is distinct from 'ocean' or j->>'motto' is distinct from 'Devise' then raise exception 'Identity snapshot missing';end if;
 clone:=public.admin_create_from_template(t::text,'Copie CI',current_date+30,current_date+59,'Description','ocean','Devise','trophy:emerald','private',false,false,true,5,'average');
 if (select count(*) from public.rules where challenge_id=clone)<>34 or exists(select 1 from public.rules x join public.rules y using(id) where x.challenge_id=c and y.challenge_id=clone) then raise exception 'Rules not independent';end if;
 if (select count(*) from public.event_successes where challenge_id=clone)<>(select count(*) from public.event_successes where challenge_id=c) or (select count(*) from public.automatic_bonuses where challenge_id=clone)<>(select count(*) from public.automatic_bonuses where challenge_id=c) then raise exception 'Rewards missing';end if;
 if exists(select 1 from public.memberships where challenge_id=clone) then raise exception 'Members copied';end if;
 club:=public.admin_create_from_template('rowing-club','Club CI',current_date,current_date+29,'','ocean','','sport-row:sapphire','public',true,true,true,null,'sum');
 if (select count(*) from public.rules where challenge_id=club)<>34 then raise exception 'Club provisional baseline changed';end if;
 perform public.admin_delete_event_template(t);
 if not exists(select 1 from public.challenges where id=clone) then raise exception 'Deleting template deleted event';end if;
 if exists(select 1 from jsonb_array_elements(public.event_catalog()) x where x->>'id' in (c::text,clone::text,club::text)) then raise exception 'Draft exposed';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 begin perform public.admin_event_templates();raise exception 'Library exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_save_event_template('10000000-0000-0000-0000-000000000001','test','',null);raise exception 'Template write allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
