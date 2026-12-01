begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
values
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,240),
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date-7,300);
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';j jsonb;begin
 j:=public.participant_profile(c,auth.uid(),current_date,0);
 if (j->>'quota_count')::bigint is distinct from 2::bigint then raise exception 'Profile cumulative quotas incorrect';end if;
 if (j->>'quota_count')::bigint is distinct from (select quota_count from public.leaderboard_with_quotas(c,current_date,false) where id=auth.uid()) then raise exception 'Profile ranking mismatch';end if;
 if (public.participant_profile(c,auth.uid(),current_date-7,50)->>'quota_count')::bigint is distinct from 2::bigint then raise exception 'Quota depends on selected week or pagination';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll('10000000-0000-0000-0000-000000000001');
do $$declare c uuid:='10000000-0000-0000-0000-000000000001';begin
 if (public.participant_profile(c,auth.uid(),current_date,0)->>'quota_count')::bigint is distinct from 0::bigint then raise exception 'Zero quota profile wrong';end if;
 if (public.participant_profile(c,'00000000-0000-0000-0000-000000000002',current_date,0)->>'quota_count')::bigint is distinct from 2::bigint then raise exception 'Other participant quota missing';end if;
 begin perform public.quota_counts(c,null);raise exception 'Internal quota helper accessible' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
