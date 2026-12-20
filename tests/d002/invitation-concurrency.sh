#!/usr/bin/env bash
set -euo pipefail
[[ "$PGHOST" == 127.0.0.1 && "$PGUSER" == d002 && "$PGDATABASE" == d002_test ]]
psql -X -v ON_ERROR_STOP=1 <<'SQL'
DO $$ BEGIN IF current_database()<>'d002_test' THEN RAISE EXCEPTION 'Not test DB'; END IF; END $$;
CREATE TABLE public.invitaciones_fixture(id uuid PRIMARY KEY, token text UNIQUE NOT NULL, usado boolean NOT NULL DEFAULT false, expira_at timestamptz NOT NULL);
INSERT INTO public.invitaciones_fixture VALUES
('10000000-0000-0000-0000-000000000001','synthetic-token',false,now()+interval '1 day'),
('10000000-0000-0000-0000-000000000002','expired-token',false,now()-interval '1 day');
SQL
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
claim="UPDATE public.invitaciones_fixture SET usado=true WHERE id='10000000-0000-0000-0000-000000000001' AND token='synthetic-token' AND usado=false AND expira_at>clock_timestamp() RETURNING id;"
PGAPPNAME=d002-invite-first psql -XAt -v ON_ERROR_STOP=1 >"$tmp/first" <<SQL &
SET statement_timeout='20s';
BEGIN;
$claim
SELECT pg_sleep(5);
COMMIT;
SQL
first=$!
ready=0
for i in $(seq 1 60); do
  if [[ $(psql -XAt -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='d002-invite-first' AND state='active' AND query LIKE 'SELECT pg_sleep(%'") == 1 ]]; then ready=1; break; fi
  sleep .05
done
[[ $ready == 1 ]]
PGAPPNAME=d002-invite-second psql -XAt -v ON_ERROR_STOP=1 >"$tmp/second" <<SQL &
SET statement_timeout='20s';
$claim
SQL
second=$!
blocked=0
for i in $(seq 1 60); do
  if [[ $(psql -XAt -c "SELECT count(*) FROM pg_stat_activity s JOIN pg_stat_activity f ON f.pid=ANY(pg_blocking_pids(s.pid)) WHERE s.application_name='d002-invite-second' AND f.application_name='d002-invite-first'") == 1 ]]; then blocked=1; break; fi
  sleep .05
done
wait "$first"; wait "$second"
[[ $blocked == 1 ]]
grep -qx 'UPDATE 1' "$tmp/first"
grep -qx 'UPDATE 0' "$tmp/second"
psql -X -v ON_ERROR_STOP=1 <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM public.invitaciones_fixture WHERE usado)<>1 THEN RAISE EXCEPTION 'Incorrect claim count'; END IF;
 UPDATE public.invitaciones_fixture SET usado=true WHERE token='expired-token' AND usado=false AND expira_at>clock_timestamp();
 IF FOUND THEN RAISE EXCEPTION 'Expired invitation accepted'; END IF;
 UPDATE public.invitaciones_fixture SET usado=true WHERE token='synthetic-token' AND usado=false AND expira_at>clock_timestamp();
 IF FOUND THEN RAISE EXCEPTION 'Replay accepted'; END IF;
END $$;
DROP TABLE public.invitaciones_fixture;
SELECT 'INVITATION PASS: observed real lock contention, exactly one claim, expiry and replay denied' AS result;
SQL
