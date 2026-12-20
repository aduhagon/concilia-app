#!/usr/bin/env bash
set -euo pipefail
[[ "$PGHOST" == "127.0.0.1" && "$PGUSER" == "d002" ]]
: "${POSTGRES_CONTAINER:?disposable CI service required}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
source_db=d002_schema_integration
restore_db=d005_package_restore
psql -X -v ON_ERROR_STOP=1 -d "$source_db" -At -c "SELECT current_database()" | grep -qx "$source_db"
psql -X -v ON_ERROR_STOP=1 -d "$source_db" -At -f tests/d005/recovery-fingerprint.sql > "$tmp/before"
test -s "$tmp/before"
start=$(date +%s)
docker exec "$POSTGRES_CONTAINER" pg_dump -U d002 -Fc "$source_db" > "$tmp/archive"
sha256sum "$tmp/archive"
psql -X -v ON_ERROR_STOP=1 -c "CREATE DATABASE $restore_db"
docker exec -i "$POSTGRES_CONTAINER" pg_restore -U d002 --exit-on-error -d "$restore_db" < "$tmp/archive"
psql -X -v ON_ERROR_STOP=1 -d "$restore_db" -At -f tests/d005/recovery-fingerprint.sql > "$tmp/after"
diff -u "$tmp/before" "$tmp/after"
psql -X -v ON_ERROR_STOP=1 -d "$restore_db" <<'SQL'
DO $verify$ BEGIN
 IF (SELECT count(*) FROM public.conciliaciones)<>3 OR (SELECT count(*) FROM public.conciliaciones WHERE periodo_id IS NULL)<>1 OR (SELECT count(*) FROM public.firmas_conciliacion)<>2 THEN RAISE EXCEPTION 'Restored evidence incomplete'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','INSERT') OR has_table_privilege('authenticated','public.periodos','DELETE') THEN RAISE EXCEPTION 'Restored grant unsafe'; END IF;
END $verify$;
SET ROLE service_role;
DO $verify$ BEGIN
 BEGIN
 PERFORM public.d002_transicion_conciliacion('70000000-0000-0000-0000-000000000098','10000000-0000-0000-0000-000000000002','reabierto','restore test');
 RAISE EXCEPTION 'Restored closed-period guard failed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $verify$;
RESET ROLE;
SQL
psql -X -v ON_ERROR_STOP=1 -d "$restore_db" -At -f tests/d005/recovery-fingerprint.sql > "$tmp/final"
diff -u "$tmp/before" "$tmp/final"
echo "D005 PASS: synthetic consolidated database restore, data hashes, policies, grants, triggers and denied transition preserved; elapsed_seconds=$(( $(date +%s) - start ))"
