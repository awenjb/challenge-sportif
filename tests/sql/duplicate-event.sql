begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.copy.source',public.admin_create_edition_v4('Source duplication CI',current_date-1,current_date+30,'Source','balanced',true,true,true,true,true)::text,true);
select public.admin_configure_event_access(current_setting('test.copy.source')::uuid,'private',false,false,true,false);
select public.admin_create_bonus(current_setting('test.copy.source')::uuid,'QR CI','',10,current_date,current_date+30);
select set_config('test.copy.target',public.admin_duplicate_event(current_setting('test.copy.source')::uuid,'Copie CI',current_date+40,current_date+71)::text,true);
reset role;
do $$declare src uuid:=current_setting('test.copy.source')::uuid; dst uuid:=current_setting('test.copy.target')::uuid; tbl text; n1 bigint;n2 bigint;begin
 if not exists(select 1 from public.challenges where id=dst and status='draft' and access_mode='private' and not listed) then raise exception 'Privacy not duplicated';end if;
 foreach tbl in array array['rules','automatic_bonuses','event_successes','collective_bonuses','bonus_events'] loop
  execute format('select count(*) from public.%I where challenge_id=$1',tbl) into n1 using src;
  execute format('select count(*) from public.%I where challenge_id=$1',tbl) into n2 using dst;
  if n1<>n2 or n1=0 then raise exception 'Copy count mismatch for %: %/%',tbl,n1,n2;end if;
 end loop;
 if exists(select 1 from public.memberships where challenge_id=dst) or exists(select 1 from public.activities where challenge_id=dst) or exists(select 1 from public.teams where challenge_id=dst) or exists(select 1 from public.bonus_claims where challenge_id=dst) then raise exception 'Historical data duplicated';end if;
 if (select code from public.event_invitation_codes where challenge_id=src)=(select code from public.event_invitation_codes where challenge_id=dst) then raise exception 'Invitation reused';end if;
 if exists(select 1 from public.bonus_events a join public.bonus_events b on a.token=b.token where a.challenge_id=src and b.challenge_id=dst) then raise exception 'QR token reused';end if;
 if exists(select 1 from public.event_successes s cross join lateral unnest(s.required_rule_ids) i where s.challenge_id=dst and not exists(select 1 from public.rules r where r.id=i and r.challenge_id=dst)) then raise exception 'Success rule mapping wrong';end if;
 if exists(select 1 from public.automatic_bonuses s cross join lateral unnest(s.selected_rule_ids) i where s.challenge_id=dst and not exists(select 1 from public.rules r where r.id=i and r.challenge_id=dst)) then raise exception 'Bonus rule mapping wrong';end if;
 if exists(select 1 from public.bonus_events b join public.challenges c on c.id=b.challenge_id where b.challenge_id=dst and (b.starts_on<c.starts_on or b.ends_on>c.ends_on)) then raise exception 'Invalid copied period';end if;
end$$;
rollback;
