begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.event',public.admin_create_bonus('10000000-0000-0000-0000-000000000001','QR CI','Bonus test',15,current_date-1,current_date+1)::text,true);
select set_config('test.token',(select e->>'token' from jsonb_array_elements(public.admin_bonus_list('10000000-0000-0000-0000-000000000001')) e where e->>'id'=current_setting('test.event')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.claim_bonus(current_setting('test.token')::uuid);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;r record;begin
 begin perform public.claim_bonus(current_setting('test.token')::uuid);raise exception 'Duplicate allowed' using errcode='P0002';exception when raise_exception then null;end;
 select * into r from public.leaderboard_details(c,(now() at time zone 'America/Toronto')::date,false) where id=auth.uid();
 if r.points is distinct from 35::numeric or r.activity_count is distinct from 2::bigint then raise exception 'QR score/count mismatch';end if;
 if (select count(*) from public.my_bonus_activities(c))<>1 then raise exception 'Own bonus missing';end if;
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'total')::integer<>2 or not exists(select 1 from jsonb_array_elements(j->'rows') a where a->>'is_bonus'='true' and a->>'quantity'='15') then raise exception 'Profile QR missing';end if;
 if not exists(select 1 from jsonb_array_elements(public.my_team_timeline(c)->'members') m where m->>'id'=auth.uid()::text and (m->'points'->-1->>'points')::numeric=35) then raise exception 'Timeline QR missing';end if;
 begin perform public.admin_bonus_list(c);raise exception 'Admin token leaked' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 begin perform public.claim_bonus(current_setting('test.token')::uuid);raise exception 'Unenrolled user claimed' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.enroll('10000000-0000-0000-0000-000000000001');
select public.claim_bonus(current_setting('test.token')::uuid);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_bonus_enabled(current_setting('test.event')::uuid,false);
do $$begin
 if (select (e->>'claim_count')::int from jsonb_array_elements(public.admin_bonus_list('10000000-0000-0000-0000-000000000001')) e where e->>'id'=current_setting('test.event'))<>2 then raise exception 'Claim count mismatch';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.claim_bonus(current_setting('test.token')::uuid);raise exception 'Anonymous claim' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
