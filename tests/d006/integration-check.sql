\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database()<>'d002_schema_integration' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $$;
BEGIN;
UPDATE public.contrapartes SET conciliador_id='10000000-0000-0000-0000-000000000001',activo=true WHERE id='30000000-0000-0000-0000-000000000001';
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.get_cuentas_operativo(auth.uid()))<>1 THEN RAISE EXCEPTION 'Own account missing'; END IF;
 IF EXISTS(SELECT 1 FROM public.get_cuentas_supervision()) THEN RAISE EXCEPTION 'Operator supervision'; END IF;
 IF (SELECT count(*) FROM public.conciliaciones)<>3 THEN RAISE EXCEPTION 'Historical access changed'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
DO $$ BEGIN IF (SELECT count(*) FROM public.get_cuentas_supervision())<>1 THEN RAISE EXCEPTION 'Supervisor account missing'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM public.get_cuentas_supervision()) OR EXISTS(SELECT 1 FROM public.conciliaciones) THEN RAISE EXCEPTION 'Foreign data visible'; END IF; END $$;
RESET ROLE;
ROLLBACK;
SELECT 'D006 integrated historical access PASS' AS evidence;
