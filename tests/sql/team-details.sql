begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.edition',public.admin_create_edition('Description CI',current_date-14,current_date+14,'Bienvenue !')::text,true);
do $$declare c uuid:=current_setting('test.edition')::uuid;copyid uuid;begin
 if (select description from public.challenges where id=c) is distinct from 'Bienvenue !' then raise exception 'Description missing';end if;
 perform public.admin_action('edit_challenge',jsonb_build_object('challenge_id',c,'name','Description CI','description','Description modifiée','starts_on',current_date-14,'ends_on',current_date+14,'max_team_size',2,'team_scoring','average'));
 copyid:=(public.admin_action('duplicate',jsonb_build_object('challenge_id',c,'name','Copie description','starts_on',current_date-14,'ends_on',current_date+14))->>'id')::uuid;
 if (select description from public.challenges where id=copyid) is distinct from 'Description modifiée' then raise exception 'Duplicate description';end if;
 perform public.admin_set_status(c,'published');
 perform public.admin_action('edit_challenge',jsonb_build_object('challenge_id',c,'name','Description CI','description','Publiée'));
 if (select description from public.challenges where id=c) is distinct from 'Publiée' then raise exception 'Published description update';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.my_team_details('10000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date);
 if j is null or (j->>'points')::numeric is distinct from 20::numeric or jsonb_array_length(j->'members')<>1 then raise exception 'Team aggregate incorrect';end if;
 if (j->'members'->0->'activities'->0->>'points')::numeric is distinct from 20::numeric then raise exception 'Sport score incorrect';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.my_team_details('10000000-0000-0000-0000-000000000001',current_date) is not null then raise exception 'Other team details leaked';end if;
 begin
 perform public.admin_create_edition('Forbidden',current_date,current_date,'x');raise exception 'Expected denial' using errcode='P0002';
 exception when raise_exception then null;end;
end$$;
select public.enroll(current_setting('test.edition')::uuid);
select public.create_team(current_setting('test.edition')::uuid,'Équipe moyenne CI');
select set_config('test.code',(select invite_code from public.my_team(current_setting('test.edition')::uuid)),true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) select current_setting('test.edition')::uuid,auth.uid(),id,(now() at time zone 'America/Toronto')::date,120 from public.rules where challenge_id=current_setting('test.edition')::uuid and label='Vélo';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.edition')::uuid);
select public.join_team(current_setting('test.edition')::uuid,current_setting('test.code'));
do $$declare j jsonb;begin
 j:=public.my_team_details(current_setting('test.edition')::uuid,(now() at time zone 'America/Toronto')::date);
 if (j->>'points')::numeric is distinct from 20::numeric or (j->>'weekly_points')::numeric is distinct from 20::numeric or jsonb_array_length(j->'members')<>2 then raise exception 'Team average / zero member incorrect';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_action('suspend','{"user_id":"00000000-0000-0000-0000-000000000002","value":true}');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.my_team_details(current_setting('test.edition')::uuid,current_date) is not null then raise exception 'Suspended account team access';end if;
end$$;
rollback;
