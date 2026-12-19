-- Run in a separate database from other fixtures.

CREATE ROLE service_role NOLOGIN;
CREATE TABLE usuarios(id uuid PRIMARY KEY,grupo_id uuid,activo boolean,rol text);
CREATE TABLE contrapartes(id uuid PRIMARY KEY,grupo_id uuid);
CREATE TABLE conciliaciones(id uuid PRIMARY KEY,contraparte_id uuid,usuario_id uuid,estado text,cerrado_por uuid,cerrado_fecha timestamptz,observacion_cierre text,aprobado_por text,aprobado_fecha date,observacion_aprobacion text);
ALTER TABLE conciliaciones ADD COLUMN reabierto_por uuid, ADD COLUMN reabierto_fecha timestamptz;
CREATE TABLE firmas_conciliacion(conciliacion_id uuid,usuario_id uuid,tipo_firma text,hash_contenido text,firmado_en timestamptz,password_verified boolean);
CREATE TABLE conciliacion_historial(conciliacion_id uuid,usuario_id uuid,estado_anterior text,estado_nuevo text,accion text,observacion text,created_at timestamptz,CHECK(observacion IS DISTINCT FROM 'inject_failure'));
CREATE TABLE audit_log(usuario_id uuid,grupo_id uuid,accion text,entidad text,entidad_id uuid,metadata jsonb,created_at timestamptz);
INSERT INTO usuarios VALUES ('00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',true,'operativo'),('00000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',true,'supervisor');
INSERT INTO contrapartes VALUES ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001');
INSERT INTO conciliaciones(id,contraparte_id,usuario_id,estado) VALUES ('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','finalizada');
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 EXECUTE format('CREATE TABLE public.%I(id uuid PRIMARY KEY, conciliacion_id uuid REFERENCES public.conciliaciones(id), payload text)',t);
 END LOOP;
END $$;
GRANT SELECT,INSERT,UPDATE ON ALL TABLES IN SCHEMA public TO service_role;
\ir transition-candidate.sql
\ir real-schema-guard.sql
DO $$ BEGIN
 IF has_function_privilege('authenticated','public.d002_transicion_conciliacion(uuid,uuid,text,text)','EXECUTE') OR has_function_privilege('anon','public.d002_transicion_conciliacion(uuid,uuid,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Public execution allowed'; END IF;
END $$;
GRANT SELECT,UPDATE ON conciliaciones TO authenticated;
SET ROLE service_role;
SELECT d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','cerrado_operativo','close');
DO $$ BEGIN
 BEGIN PERFORM d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','aprobado','inject_failure'); RAISE EXCEPTION 'Failure not injected'; EXCEPTION WHEN check_violation THEN NULL; END;
 IF (SELECT estado FROM conciliaciones) <> 'cerrado_operativo' OR (SELECT count(*) FROM firmas_conciliacion) <> 1 OR (SELECT count(*) FROM audit_log) <> 1 THEN RAISE EXCEPTION 'Rollback failed'; END IF;
END $$;
SELECT d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','aprobado','approve');
DO $$ BEGIN
 IF (SELECT estado FROM conciliaciones) <> 'aprobado' OR (SELECT count(*) FROM firmas_conciliacion WHERE password_verified AND length(hash_contenido)=64) <> 2 OR (SELECT count(*) FROM conciliacion_historial) <> 2 OR (SELECT count(*) FROM audit_log) <> 2 THEN RAISE EXCEPTION 'Incomplete transition'; END IF;
END $$;
RESET ROLE;
SET ROLE authenticated;
DO $$ BEGIN
 BEGIN UPDATE conciliaciones SET estado='reabierto',reabierto_por='00000000-0000-0000-0000-000000000002',reabierto_fecha=now(),aprobado_por=NULL,aprobado_fecha=NULL,cerrado_por=NULL,cerrado_fecha=NULL; RAISE EXCEPTION 'Direct reopen accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET ROLE service_role;
DO $$ BEGIN
 BEGIN PERFORM d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','reabierto','unauthorized'); RAISE EXCEPTION 'Operative reopened'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','reabierto',' '); RAISE EXCEPTION 'Blank reason accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','reabierto','inject_failure'); RAISE EXCEPTION 'Failure not injected'; EXCEPTION WHEN check_violation THEN NULL; END;
 IF (SELECT estado FROM conciliaciones) <> 'aprobado' OR (SELECT count(*) FROM firmas_conciliacion) <> 2 THEN RAISE EXCEPTION 'Reopen rollback failed'; END IF;
END $$;
SELECT d002_transicion_conciliacion('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','reabierto','documented reason');
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM conciliaciones WHERE estado='reabierto' AND reabierto_por='00000000-0000-0000-0000-000000000002' AND reabierto_fecha IS NOT NULL AND aprobado_por IS NULL AND cerrado_por IS NULL) OR (SELECT count(*) FROM firmas_conciliacion) <> 2 OR (SELECT count(*) FROM conciliacion_historial) <> 3 OR (SELECT count(*) FROM audit_log) <> 3 THEN RAISE EXCEPTION 'Reopen evidence incomplete'; END IF;
END $$;
RESET ROLE;
