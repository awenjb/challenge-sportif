begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.my_account_overview();
 if jsonb_array_length(j->'editions')<>1 or j->'editions'->0->>'name'<>'Historique' or j->'editions'->0->>'team'<>'Équipe 1' then raise exception 'Own memberships incorrect: %',j;end if;
 if j->'editions'->0 ? 'invite_code' or j->'editions'->0 ? 'email' then raise exception 'Unexpected sensitive data';end if;
 if j->>'deletion_requested_at' is not null then raise exception 'Unexpected request';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.my_account_overview()->'editions' is distinct from '[]'::jsonb then raise exception 'Another account memberships exposed';end if;
 begin perform public.success_awards_from_bonuses('10000000-0000-0000-0000-000000000001',auth.uid(),true,'[]'::jsonb);raise exception 'Private evaluator exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;
