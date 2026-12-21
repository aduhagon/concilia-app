#!/usr/bin/env bash
# Integration concurrency regression, only against the disposable CI fixture databases.
set -euo pipefail
[[ "$PGHOST" == 127.0.0.1 && "$PGUSER" == d002 && "$PGDATABASE" == d002_test ]] || { echo 'Unexpected database environment'; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
race() {
  local db=$1 stmt=$2 expected=$3 first second ready=0 blocked=0
  PGAPPNAME=d002-candidate-first psql -X -d "$db" -v ON_ERROR_STOP=1 -v VERBOSITY=verbose >"$tmp/first" 2>&1 <<SQL &
SET statement_timeout='20s';
SET ROLE service_role;
BEGIN;
$stmt
SELECT pg_sleep(5);
COMMIT;
SQL
  first=$!
  for i in $(seq 1 60); do
    if [[ $(psql -XAt -d "$db" -c "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND application_name='d002-candidate-first' AND state='active' AND query LIKE 'SELECT pg_sleep(%'") == 1 ]]; then ready=1; break; fi
    sleep .05
  done
  if [[ $ready != 1 ]]; then cat "$tmp/first"; wait "$first" || true; echo 'First transaction did not reach hold point'; return 1; fi
  PGAPPNAME=d002-candidate-second psql -X -d "$db" -v ON_ERROR_STOP=1 -v VERBOSITY=verbose >"$tmp/second" 2>&1 <<SQL &
SET statement_timeout='20s';
SET ROLE service_role;
$stmt
SQL
  second=$!
  for i in $(seq 1 60); do
    if [[ $(psql -XAt -d "$db" -c "SELECT count(*) FROM pg_stat_activity s JOIN pg_stat_activity f ON f.pid=ANY(pg_blocking_pids(s.pid)) WHERE s.datname=current_database() AND s.application_name='d002-candidate-second' AND f.application_name='d002-candidate-first'") == 1 ]]; then blocked=1; break; fi
    sleep .05
  done
  wait "$first" || { cat "$tmp/first"; return 1; }
  if wait "$second"; then cat "$tmp/second"; echo 'Concurrent duplicate unexpectedly accepted'; return 1; fi
  [[ $blocked == 1 ]] || { cat "$tmp/second"; echo 'No overlapping transaction observed'; return 1; }
  grep -Eq "ERROR:[[:space:]]+$expected:" "$tmp/second" || { cat "$tmp/second"; return 1; }
  echo "Observed lock contention; duplicate rejected with SQLSTATE $expected"
}
save=$(cat <<'SQL'
SELECT public.d002_guardar_conciliacion(
 '70000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',
 '{"contraparte_id":"30000000-0000-0000-0000-000000000001","cuenta_proveedor_id":"50000000-0000-0000-0000-000000000001","periodo_id":"60000000-0000-0000-0000-000000000001"}'::jsonb,
 jsonb_build_array(jsonb_build_object('id','80000000-0000-0000-0000-000000000003','origen','compania','nombre_original','race-a.xlsx','hash_sha256',repeat('a',64),'filas_detectadas',1,'filas_procesadas',1),
 jsonb_build_object('id','80000000-0000-0000-0000-000000000004','origen','contraparte','nombre_original','race-b.xlsx','hash_sha256',repeat('b',64),'filas_detectadas',1,'filas_procesadas',1)),
 '[{"id":"90000000-0000-0000-0000-000000000003","archivo_fuente_id":"80000000-0000-0000-0000-000000000003","origen":"compania","estado_conciliacion":"pendiente"},{"id":"90000000-0000-0000-0000-000000000004","archivo_fuente_id":"80000000-0000-0000-0000-000000000004","origen":"contraparte","estado_conciliacion":"pendiente"}]'::jsonb,
 '[{"tipo":"N_a_1","movs_lado_n":["90000000-0000-0000-0000-000000000003"],"mov_lado_1":"90000000-0000-0000-0000-000000000004"}]'::jsonb,
 '[{"nivel_match":1,"criterio":"synthetic","mov_compania_id":"90000000-0000-0000-0000-000000000003","mov_contraparte_id":"90000000-0000-0000-0000-000000000004"}]'::jsonb);
SQL
)
race d002_save_candidate "$save" 23505
psql -X -d d002_save_candidate -v ON_ERROR_STOP=1 <<'SQL'
DO $test$
DECLARE p uuid := '70000000-0000-0000-0000-000000000002';
BEGIN
 IF (SELECT count(*) FROM conciliaciones WHERE id=p AND estado='finalizada')<>1
 OR (SELECT count(*) FROM archivos_fuente WHERE conciliacion_id=p)<>2
 OR (SELECT count(*) FROM movimientos WHERE conciliacion_id=p)<>2
 OR (SELECT count(*) FROM matches_agrupados WHERE conciliacion_id=p)<>1
 OR (SELECT count(*) FROM motor_decisiones WHERE conciliacion_id=p)<>1
 OR (SELECT count(*) FROM audit_log WHERE entidad_id=p)<>1
 THEN RAISE EXCEPTION 'Concurrent full-table save inconsistent'; END IF;
END $test$;
SELECT 'Concurrent full-table save preserved every related row exactly once' AS result;
SQL
race d002_transition "SELECT public.d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','reabierto','concurrent reopen');" 42501
psql -X -d d002_transition -v ON_ERROR_STOP=1 <<'SQL'
DO $test$ BEGIN
 IF (SELECT estado FROM conciliaciones)<>'reabierto'
 OR (SELECT count(*) FROM firmas_conciliacion)<>4
 OR (SELECT count(*) FROM conciliacion_historial)<>6
 OR (SELECT count(*) FROM audit_log)<>6 THEN RAISE EXCEPTION 'Concurrent reopen inconsistent'; END IF;
END $test$;
SET ROLE service_role;
SELECT public.d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','cerrado_operativo','concurrent cycle close');
RESET ROLE;
SQL
race d002_transition "SELECT public.d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','aprobado','concurrent approval');" 42501
psql -X -d d002_transition -v ON_ERROR_STOP=1 <<'SQL'
DO $test$ BEGIN
 IF (SELECT estado FROM conciliaciones)<>'aprobado'
 OR (SELECT count(*) FROM firmas_conciliacion)<>6
 OR (SELECT count(*) FROM conciliacion_historial)<>8
 OR (SELECT count(*) FROM audit_log)<>8
 OR NOT EXISTS(SELECT 1 FROM firmas_conciliacion WHERE tipo_firma='aprobacion_supervisor' AND hash_contenido=public.d002_evidence_hash(conciliacion_id))
 THEN RAISE EXCEPTION 'Concurrent approval inconsistent'; END IF;
END $test$;
SELECT 'Concurrent reopening and approval preserved state, history, signatures and digest' AS result;
SQL
