#!/usr/bin/env bash
set -euo pipefail
export PGDATABASE=d005_period_test
[[ "$PGHOST" == "127.0.0.1" ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
actor=10000000-0000-0000-0000-000000000001
group=20000000-0000-0000-0000-000000000001
# Independent synthetic periods: A closure wins, B reopening wins.
psql -X -v ON_ERROR_STOP=1 <<SQL
INSERT INTO public.periodos VALUES
('30000000-0000-0000-0000-000000000002','$group','Race A','abierto',now()),
('30000000-0000-0000-0000-000000000003','$group','Race B','abierto',now());
INSERT INTO public.conciliaciones VALUES
('40000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000002','aprobado'),
('40000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000003','aprobado');
SQL
ready() {
 for i in $(seq 1 60); do
  if psql -X -Atc "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND application_name='$1' AND wait_event='PgSleep'" | grep -qx 1; then return 0; fi
  sleep 0.1
 done
 return 1
}
PGAPPNAME=d005_period_close psql -X -v ON_ERROR_STOP=1 >"$tmp/close" 2>&1 <<SQL &
BEGIN;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','$actor',false);
SELECT public.cerrar_periodo('30000000-0000-0000-0000-000000000002');
SELECT pg_sleep(4);
COMMIT;
SQL
pid=$!
if ! ready d005_period_close; then cat "$tmp/close"; wait "$pid" || true; exit 1; fi
set +e
psql -X -v ON_ERROR_STOP=1 >"$tmp/reopen_denied" 2>&1 <<SQL
SET ROLE service_role;
UPDATE public.conciliaciones SET estado='reabierto' WHERE id='40000000-0000-0000-0000-000000000002';
SQL
rc=$?
set -e
wait "$pid"
test "$rc" -ne 0
grep -q 'Period closed or unavailable' "$tmp/reopen_denied"
PGAPPNAME=d005_period_reopen psql -X -v ON_ERROR_STOP=1 >"$tmp/reopen" 2>&1 <<SQL &
BEGIN;
SET ROLE service_role;
UPDATE public.conciliaciones SET estado='reabierto' WHERE id='40000000-0000-0000-0000-000000000003';
SELECT pg_sleep(4);
COMMIT;
SQL
pid=$!
if ! ready d005_period_reopen; then cat "$tmp/reopen"; wait "$pid" || true; exit 1; fi
psql -X -v ON_ERROR_STOP=1 <<SQL
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','$actor',false);
DO \$test\$ BEGIN
 IF (public.cerrar_periodo('30000000-0000-0000-0000-000000000003')->>'ok') IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Pending reconciliation allowed closure'; END IF;
END \$test\$;
SQL
wait "$pid"
psql -X -v ON_ERROR_STOP=1 <<'SQL'
DO $test$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.periodos p JOIN public.conciliaciones c ON c.periodo_id=p.id WHERE p.id='30000000-0000-0000-0000-000000000002' AND p.estado='cerrado' AND c.estado='aprobado') THEN RAISE EXCEPTION 'Closure-wins invariant failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.periodos p JOIN public.conciliaciones c ON c.periodo_id=p.id WHERE p.id='30000000-0000-0000-0000-000000000003' AND p.estado='abierto' AND c.estado='reabierto') THEN RAISE EXCEPTION 'Reopen-wins invariant failed'; END IF;
 IF (SELECT count(*) FROM public.audit_log)<>2 THEN RAISE EXCEPTION 'Unexpected audit count'; END IF;
END $test$;
SQL
echo "D005 PASS: both orderings preserve accounting period consistency"
