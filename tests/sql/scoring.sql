begin;
do $$begin
 if (select points from public.score_members('10000000-0000-0000-0000-000000000001',current_date))<>20 then raise exception 'Existing score changed';end if;
 if public.compute_rule_points(720,3,300,0.5,600,0.25,null,'none')<>160 then raise exception 'Three tier score incorrect';end if;
 if public.compute_rule_points(8,3,300,0.5,null,0,null,'floor')<>2 or public.compute_rule_points(8,3,300,0.5,null,0,null,'nearest')<>3 then raise exception 'Rounding incorrect';end if;
 if public.compute_rule_points(720,3,300,0.5,600,0.25,110,'none')<>110 then raise exception 'Cap incorrect';end if;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid; r uuid; copyid uuid;begin
 c:=public.admin_create_challenge('Paliers CI',current_date-1,current_date+2);
 perform public.admin_action('save_rule',jsonb_build_object('challenge_id',c,'label','Test paliers','unit','km','units_per_point',3,'full_rate_limit',300,'excess_rate',0.5,'second_rate_limit',600,'final_rate',0.25,'weekly_points_cap',110,'rounding','floor'));
 select id into r from public.rules where challenge_id=c and label='Test paliers';
 perform public.admin_action('save_rule',jsonb_build_object('challenge_id',c,'rule_id',r,'label','Test paliers','unit','km','units_per_point',3,'full_rate_limit',700,'excess_rate',0.5,'second_rate_limit',900,'final_rate',0.25,'weekly_points_cap',120,'rounding','nearest'));
 copyid:=(public.admin_action('duplicate',jsonb_build_object('challenge_id',c,'name','Copie CI','starts_on',current_date-1,'ends_on',current_date+2))->>'id')::uuid;
 if not exists(select 1 from public.rules where challenge_id=copyid and label='Test paliers' and second_rate_limit=900 and weekly_points_cap=120 and rounding='nearest') then raise exception 'Duplicate settings lost';end if;
end$$;
rollback;
