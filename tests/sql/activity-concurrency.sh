#!/usr/bin/env bash
# CI database only. Hold the ranking lock in a second session while writing.
set -euo pipefail
psql_ci() { psql -h localhost -U postgres -d challenge_test -v ON_ERROR_STOP=1 "$@"; }
cid=10000000-0000-0000-0000-000000000991
rid=20000000-0000-0000-0000-000000000991
psql_ci <<SQL
insert into public.challenges(id,name,starts_on,ends_on,status) values ('$cid','Concurrence CI',(now() at time zone 'America/Toronto')::date-14,(now() at time zone 'America/Toronto')::date+7,'draft');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values ('$rid','$cid','Marche','km',1,30,0,1);
insert into public.memberships(challenge_id,user_id) values ('$cid','00000000-0000-0000-0000-000000000002');
update public.challenges set status='published' where id='$cid';
SQL
# Hold both the old lock (to catch regressions) and the current lock key.
fifo_dir=$(mktemp -d)
mkfifo "$fifo_dir/lock.sql"
# Open the FIFO for reading and writing before starting psql, so neither open blocks.
exec 3<>"$fifo_dir/lock.sql"
PGAPPNAME=activity_cache_lock_ci psql_ci -q <"$fifo_dir/lock.sql" 3>&- &
lock_pid=$!
cat >&3 <<SQL
begin;
select pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:$cid',0));
select pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:$cid:'||date_trunc('week',(now() at time zone 'America/Toronto'))::date::text,0));
SQL
cleanup() {
  printf 'rollback;\n\\q\n' >&3 || true
  exec 3>&-
  wait "$lock_pid" 2>/dev/null || true
  rm -rf "$fifo_dir"
}
trap cleanup EXIT
for i in {1..50}; do
  locks=$(psql_ci -qAtc "select count(*) from pg_locks l join pg_stat_activity a on a.pid=l.pid where a.application_name='activity_cache_lock_ci' and l.locktype='advisory' and l.granted")
  if [[ "$locks" == 2 ]]; then break; fi
  sleep 0.1
done
[[ "$locks" == 2 ]]
psql_ci <<SQL
begin;
\timing on
set local lock_timeout='750ms';
set local statement_timeout='15s';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values ('$cid',auth.uid(),'$rid',(now() at time zone 'America/Toronto')::date,20);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values ('$cid',auth.uid(),'$rid',(now() at time zone 'America/Toronto')::date,20);
commit;
SQL
echo 'PASS: first and second activity write while ranking advisory locks held'
cleanup
trap - EXIT
psql_ci <<SQL
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do \$\$declare j jsonb;begin
 j:=public.ranking_bundle('$cid',(now() at time zone 'America/Toronto')::date);
 if (j->'individual'->0->>'points')::numeric is distinct from 30 or (j->'individual'->0->>'quota_count')::int is distinct from 1 then raise exception 'Rank after concurrent writes: %',j;end if;
end\$\$;
rollback;
SQL
# No production data. This fixture is in the disposable CI database.
psql_ci -c "delete from public.activities where challenge_id='$cid'"
psql_ci -c "delete from public.challenges where id='$cid'"
