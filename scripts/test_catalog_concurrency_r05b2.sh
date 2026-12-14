#!/usr/bin/env bash
# GitHub runner only, synthetic Docker Postgres service on loopback.
set -euo pipefail
suite="${1:-}"
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_WORKSPACE:-}" != "" ]] || { echo "STOP: disposable CI only"; exit 1; }
case "$suite" in offers|reviews) ;; *) exit 1 ;; esac
psqlrun() {
 docker run --rm --network host -v "$GITHUB_WORKSPACE:/repo:ro" -w /repo \
  -e PGPASSWORD=synthetic-local-only postgres:17 \
  psql -X -h 127.0.0.1 -U postgres -d catalog_disposable -v ON_ERROR_STOP=1 "$@"
}
[[ "$(psqlrun -Atc 'select current_database()')" == catalog_disposable ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ "$suite" == offers ]]; then
 psqlrun -v disposable=1 -f scripts/test_catalog_offer_patch_setup.sql
 cat >"$tmp/first.sql" <<'SQL'
set application_name='catalog_test_first';
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare r jsonb; begin
 r:=public.catalog_offer_import_v1(private.catalog_test_batch());
 if r->>'existing_batch'<>'false' or (r->>'new_facts')::int<>2 then raise exception 'FAIL first import'; end if;
end $$;
select pg_sleep(12);
commit;
SQL
 cat >"$tmp/second.sql" <<'SQL'
set application_name='catalog_test_second';
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare r jsonb; begin
 r:=public.catalog_offer_import_v1(private.catalog_test_batch());
 if r->>'existing_batch'<>'true' or (r->>'new_facts')::int<>0 then raise exception 'FAIL concurrent idempotency'; end if;
end $$;
commit;
SQL
 final="do \$\$ begin if (select count(*) from public.catalog_offer_batches)<>1 or (select count(*) from public.catalog_offer_facts)<>2 or (select count(*) from public.catalog_offer_sources)<>2 then raise exception 'FAIL duplicate import'; end if; end \$\$;"
else
 psqlrun -v disposable=1 -f scripts/test_catalog_review_navigation_r05b2.sql
 cat >"$tmp/first.sql" <<'SQL'
set application_name='catalog_test_first';
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare o jsonb; r jsonb; begin
 o:=public.catalog_review_get_v1('purchase','1')->'observation';
 r:=public.catalog_review_append_v1('purchase','1',o->>'fact_revision',o->>'identity_revision',0,'draft','{}');
 if r->>'decision'<>'draft' then raise exception 'FAIL first review'; end if;
end $$;
select pg_sleep(12);
commit;
SQL
 cat >"$tmp/second.sql" <<'SQL'
set application_name='catalog_test_second';
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare o jsonb; begin
 o:=public.catalog_review_get_v1('purchase','1')->'observation';
 begin
  perform public.catalog_review_append_v1('purchase','1',o->>'fact_revision',o->>'identity_revision',0,'draft','{}');
  raise exception 'FAIL concurrent overwrite';
 exception when serialization_failure then null; end;
end $$;
commit;
SQL
 final="do \$\$ begin if (select count(*) from private.catalog_review_events_v1)<>1 then raise exception 'FAIL duplicate review'; end if; end \$\$;"
fi
# Use independent sessions. Require positive observation of both the granted lock and the waiter.
# stdin must be attached to the temporary postgres client container.
client() { docker run --rm -i --network host -e PGPASSWORD=synthetic-local-only postgres:17 psql -X -h 127.0.0.1 -U postgres -d catalog_disposable -v ON_ERROR_STOP=1; }
wait_lock() {
 local name="$1" granted="$2"
 for _ in $(seq 1 25); do
  if [[ "$(psqlrun -Atc "select count(*) from pg_locks l join pg_stat_activity a on a.pid=l.pid where a.application_name='$name' and l.locktype='advisory' and l.granted=$granted")" != 0 ]]; then return 0; fi
  sleep 0.25
 done
 echo "FAIL: advisory lock state not observed ($name $granted)"
 return 1
}
client <"$tmp/first.sql" >"$tmp/first.log" 2>&1 & first=$!
wait_lock catalog_test_first true
client <"$tmp/second.sql" >"$tmp/second.log" 2>&1 & second=$!
wait_lock catalog_test_second false
wait "$first" || { cat "$tmp/first.log"; exit 1; }
wait "$second" || { cat "$tmp/second.log"; exit 1; }
psqlrun -c "$final"
echo "PASS: actual concurrent sessions ($suite), observed lock and waiter, verified final row counts"
