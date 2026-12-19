#!/usr/bin/env bash
set -euo pipefail
id=10000000-0000-0000-0000-000000000002
actor=20000000-0000-0000-0000-000000000001
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
psql -X -v ON_ERROR_STOP=1 >"$tmp/first" 2>&1 <<SQL &
BEGIN;
SELECT d002_save.save('$id','$actor','[]'::jsonb);
SELECT pg_sleep(3);
COMMIT;
SQL
first=$!
# Wait for the first session to hold its uncommitted transaction.
for i in $(seq 1 50); do
  if [[ $(psql -XAt -c "SELECT count(*) FROM pg_stat_activity WHERE pid <> pg_backend_pid() AND query LIKE 'SELECT pg_sleep(3)%' AND state='active'") -gt 0 ]]; then break; fi
  sleep .05
done
if psql -X -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "SELECT d002_save.save('$id','$actor','[]'::jsonb)" >"$tmp/second" 2>&1; then
  wait "$first"
  echo 'Concurrent duplicate accepted'; exit 1
fi
wait "$first"
grep -q '23505' "$tmp/second"
[[ $(psql -XAt -c "SELECT count(*) FROM d002_save.header WHERE id='$id'") == 1 ]]
[[ $(psql -XAt -c "SELECT count(*) FROM d002_save.evidence WHERE id='$id'") == 1 ]]
echo 'Concurrent duplicate rejected; original transaction preserved'
