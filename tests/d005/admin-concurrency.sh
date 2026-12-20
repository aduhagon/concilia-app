#!/usr/bin/env bash
set -euo pipefail
export PGDATABASE=d005_admin_test
[[ "$PGHOST" == "127.0.0.1" ]]
psql -X -v ON_ERROR_STOP=1 -f tests/d005/admin-fixture.sql
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
actor="90000000-0000-0000-0000-000000000001"
a="10000000-0000-0000-0000-000000000001"
b="10000000-0000-0000-0000-000000000002"
psql -X -v ON_ERROR_STOP=1 >"$tmp/first" 2>&1 <<SQL &
BEGIN;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','$actor',false);
SELECT public.set_usuario_activo('$a',false);
SELECT pg_sleep(3);
COMMIT;
SQL
pid=$!
# Confirm the first connection holds the group row lock before starting the second.
ready=0
for i in $(seq 1 40); do
 if psql -X -Atc "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND query LIKE 'SELECT pg_sleep(3)%' AND state='active'" | grep -qx 1; then ready=1; break; fi
 sleep 0.1
done
if [[ "$ready" != 1 ]]; then cat "$tmp/first"; wait "$pid" || true; exit 1; fi
set +e
psql -X -v ON_ERROR_STOP=1 >"$tmp/second" 2>&1 <<SQL
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','$actor',false);
SELECT public.set_usuario_activo('$b',false);
SQL
rc=$?
set -e
wait "$pid"
test "$rc" -ne 0
grep -q 'Cannot disable last active administrator' "$tmp/second"
test "$(psql -X -Atc "SELECT count(*) FROM public.usuarios WHERE rol='admin' AND activo")" = 1
echo "D005 PASS: concurrent administrator deactivation leaves one active administrator"
