begin;
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview) values
 ('10000000-0000-0000-0000-000000000971','Privé portail CI',current_date-7,current_date+7,'published','private',false,false),
 ('10000000-0000-0000-0000-000000000972','Autre portail CI',current_date-7,current_date+7,'published','private',false,false);
insert into public.memberships(challenge_id,user_id) values
 ('10000000-0000-0000-0000-000000000971','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000972','00000000-0000-0000-0000-000000000003');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001'; private_id uuid:='10000000-0000-0000-0000-000000000971'; other_id uuid:='10000000-0000-0000-0000-000000000972'; j jsonb;b jsonb; person jsonb;team_row jsonb;begin
 j:=public.my_portal_stats(array[c,private_id,other_id,c]);
 if not (j ? c::text and j ? private_id::text) or j ? other_id::text then raise exception 'Portal membership access failure %',j;end if;
 b:=public.ranking_bundle(c,date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date);
 select x into person from jsonb_array_elements(b->'individual') x where x->>'id'=auth.uid()::text;
 select x into team_row from jsonb_array_elements(b->'teams') x where x->>'id'='30000000-0000-0000-0000-000000000001';
 if j->(c::text)->'points' is distinct from person->'points' or j->(c::text)->'rank' is distinct from person->'total_rank' or j->(c::text)->'team_rank' is distinct from team_row->'total_rank' then raise exception 'Portal ranking mismatch %',j;end if;
 if j->(private_id::text)->'team_rank' is distinct from 'null'::jsonb then raise exception 'Unexpected team %',j;end if;
 if public.my_portal_stats('{}')<>'{}'::jsonb then raise exception 'Empty batch not empty';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.my_portal_stats('{}');raise exception 'Anon access' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
rollback;
