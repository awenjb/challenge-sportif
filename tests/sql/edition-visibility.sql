begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.visibility',public.admin_create_edition('Brouillon privé CI',current_date-1,current_date+7,'Description privée')::text,true);
do $$begin
 if not exists(select 1 from public.challenges where id=current_setting('test.visibility')::uuid and status='draft') then raise exception 'Admin cannot see draft';end if;
 if not exists(select 1 from public.rules where challenge_id=current_setting('test.visibility')::uuid) then raise exception 'Admin cannot see draft rules';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:=current_setting('test.visibility')::uuid;begin
 if exists(select 1 from public.challenges where id=c) or exists(select 1 from public.rules where challenge_id=c) then raise exception 'Draft data leaked to participant';end if;
 if exists(select 1 from public.leaderboard(c,current_date,false)) then raise exception 'Draft leaderboard leaked';end if;
 begin perform public.enroll(c);raise exception 'Expected denied draft enrollment' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_set_status(current_setting('test.visibility')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if not exists(select 1 from public.challenges where id=current_setting('test.visibility')::uuid) then raise exception 'Published edition hidden';end if;
 if not exists(select 1 from public.rules where challenge_id=current_setting('test.visibility')::uuid) then raise exception 'Published rules hidden';end if;
end$$;
rollback;
