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

-- Reproduce observed audit_log SELECT policy in disposable database only.
RESET ROLE;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS audit_log_select ON public.audit_log;
CREATE POLICY audit_log_select ON public.audit_log FOR SELECT TO authenticated USING (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() IN ('admin','supervisor'));
GRANT SELECT ON public.audit_log TO authenticated;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
DO $audit$ BEGIN IF NOT EXISTS(SELECT 1 FROM public.audit_log WHERE grupo_id='20000000-0000-0000-0000-000000000001') THEN RAISE EXCEPTION 'Supervisor audit missing'; END IF; END $audit$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
DO $audit$ BEGIN IF EXISTS(SELECT 1 FROM public.audit_log WHERE grupo_id='20000000-0000-0000-0000-000000000001') THEN RAISE EXCEPTION 'Foreign audit visible'; END IF; END $audit$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
DO $audit$ BEGIN IF EXISTS(SELECT 1 FROM public.audit_log) THEN RAISE EXCEPTION 'Operator transactional audit visible'; END IF; END $audit$;
RESET ROLE;
-- Minimal operational audit projection, observed ownership policy.
CREATE TABLE public.auditoria (usuario_id uuid NOT NULL, accion text NOT NULL);
ALTER TABLE public.auditoria ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.auditoria TO authenticated;
CREATE POLICY auditoria_insert ON public.auditoria FOR INSERT TO authenticated WITH CHECK (usuario_id = auth.uid());
GRANT SELECT (id, grupo_id) ON public.usuarios TO authenticated;
CREATE POLICY auditoria_select ON public.auditoria FOR SELECT TO authenticated USING (usuario_id IN (SELECT u.id FROM public.usuarios u WHERE u.grupo_id=public.get_mi_grupo_id()));
INSERT INTO public.auditoria VALUES ('10000000-0000-0000-0000-000000000001','fixture');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
DO $oper$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.auditoria WHERE accion='fixture') THEN RAISE EXCEPTION 'Own group audit missing'; END IF;
 BEGIN INSERT INTO public.auditoria VALUES ('10000000-0000-0000-0000-000000000001','forged'); RAISE EXCEPTION 'Forged actor allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE public.auditoria SET accion='changed' WHERE accion='fixture';
 IF FOUND THEN RAISE EXCEPTION 'Audit update allowed'; END IF;
 DELETE FROM public.auditoria WHERE accion='fixture';
 IF FOUND THEN RAISE EXCEPTION 'Audit delete allowed'; END IF;
END $oper$;
INSERT INTO public.auditoria VALUES ('10000000-0000-0000-0000-000000000002','own');
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
DO $oper$ BEGIN IF EXISTS(SELECT 1 FROM public.auditoria) THEN RAISE EXCEPTION 'Foreign operational audit visible'; END IF; END $oper$;
RESET ROLE;
-- Candidate privilege hardening, disposable transaction only.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.audit_log FROM PUBLIC, anon, authenticated;
DO $priv$ BEGIN
 IF has_table_privilege('authenticated','public.audit_log','INSERT') OR has_table_privilege('authenticated','public.audit_log','UPDATE') OR has_table_privilege('authenticated','public.audit_log','DELETE') OR has_table_privilege('authenticated','public.audit_log','TRUNCATE') THEN RAISE EXCEPTION 'Direct audit write privilege remains'; END IF;
END $priv$;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
DO $priv$ BEGIN
 BEGIN INSERT INTO public.audit_log(usuario_id,grupo_id,accion) VALUES(auth.uid(),public.get_mi_grupo_id(),'synthetic-forgery'); RAISE EXCEPTION 'Direct audit insertion allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $priv$;
RESET ROLE;
ROLLBACK;
SELECT 'D006 transactional audit direct write denial PASS' AS evidence;
SELECT 'D006 operational audit projection PASS' AS evidence;
SELECT 'D006 transactional audit read fixture PASS' AS evidence;
SELECT 'D006 integrated historical access PASS' AS evidence;
