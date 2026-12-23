\set ON_ERROR_STOP on
-- Fresh synthetic database, existing schema fixture with broad client grants.
-- Disposable browser fixture only. The identical core schema and D002 candidates are used.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not disposable browser fixture database'; END IF; END $guard$;
-- One isolated database for the actual candidate save, transitions and safeguards.
\set ON_ERROR_STOP on



\ir ../d002/schema-shape.sql
INSERT INTO grupos_trabajo VALUES ('20000000-0000-0000-0000-000000000001'),('20000000-0000-0000-0000-000000000002');
INSERT INTO auth.users SELECT ('10000000-0000-0000-0000-00000000000'||n)::uuid FROM generate_series(1,5) n;
INSERT INTO usuarios(id,grupo_id,nombre,email,rol,primer_login,activo)
SELECT id, CASE WHEN n=3 THEN '20000000-0000-0000-0000-000000000002'::uuid ELSE '20000000-0000-0000-0000-000000000001'::uuid END,
 'Synthetic actor '||n,'fixture-'||n||'@example.invalid',CASE WHEN n=1 THEN 'operativo' ELSE 'supervisor' END,n=4,n<>5
FROM (SELECT id,row_number() OVER(ORDER BY id) n FROM auth.users) x;
INSERT INTO contrapartes(id,grupo_id,nombre,categoria) VALUES ('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Synthetic supplier','A');
INSERT INTO sociedades(id,grupo_id,nombre) VALUES ('40000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Synthetic company');
INSERT INTO cuentas_proveedor(id,contraparte_id,sociedad_id,cuenta_interna) VALUES ('50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','TEST');
INSERT INTO periodos(id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado) VALUES ('60000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Diciembre 2026',2026,12,'2026-12-01','2026-12-31','abierto');
GRANT SELECT,INSERT,UPDATE,DELETE ON ALL TABLES IN SCHEMA public TO service_role;
-- Deliberately broad direct client grants in this fixture: guard tests cannot pass merely due to absent privileges.
GRANT SELECT,INSERT,UPDATE,DELETE ON conciliaciones,movimientos,archivos_fuente,matches_agrupados,motor_decisiones,firmas_conciliacion,conciliacion_historial TO authenticated;

CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE TABLE public.reclamos(id uuid PRIMARY KEY,grupo_id uuid,estado text,fecha_limite date,escalado boolean,escalado_fecha timestamptz,escalado_por uuid,prioridad text,updated_at timestamptz);
INSERT INTO reclamos(id,grupo_id,estado,fecha_limite,escalado,prioridad) VALUES
('a0000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','abierto',current_date-1,false,'baja'),
('a0000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','abierto',current_date-1,false,'baja');

CREATE FUNCTION public.get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT grupo_id FROM public.usuarios WHERE id=auth.uid() $$;
CREATE FUNCTION public.get_mi_rol() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT rol FROM public.usuarios WHERE id=auth.uid() $$;
ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY usuarios_select ON public.usuarios FOR SELECT TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_insert ON public.usuarios FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_update ON public.usuarios FOR UPDATE TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY audit_log_insert ON public.audit_log FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado,resumen)
VALUES('70000000-0000-0000-0000-000000000099','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001','finalizada','{}');
-- Historical shapes observed in the production preflight, synthetic values only.
INSERT INTO public.periodos(id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado)
VALUES('60000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','Noviembre 2026',2026,11,'2026-11-01','2026-11-30','cerrado');
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado,resumen)
VALUES
('70000000-0000-0000-0000-000000000097','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',NULL,'finalizada','{}'),
('70000000-0000-0000-0000-000000000098','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000002','aprobado','{}');
CREATE TEMP TABLE baseline_periods AS SELECT id,to_jsonb(p) AS payload FROM public.periodos p WHERE estado='cerrado';
CREATE TEMP TABLE baseline_evidence AS SELECT id,to_jsonb(c) AS payload FROM public.conciliaciones c;

ALTER ROLE service_role BYPASSRLS;

ALTER TABLE public.grupos_trabajo ADD COLUMN activo boolean NOT NULL DEFAULT true;
CREATE TABLE public.super_admins(user_id uuid PRIMARY KEY);
CREATE FUNCTION public.es_super_admin() RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path='' AS $fn$ SELECT EXISTS(SELECT 1 FROM public.super_admins WHERE user_id=auth.uid()) $fn$;
-- Disposable browser DB only; notification shape verified from catalog, not a complete production clone.
CREATE TABLE public.notificaciones(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),usuario_id uuid NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,tipo text NOT NULL,titulo text NOT NULL,mensaje text NOT NULL,leida boolean NOT NULL DEFAULT false,conciliacion_id uuid REFERENCES public.conciliaciones(id) ON DELETE CASCADE,origen_id uuid REFERENCES public.usuarios(id) ON DELETE SET NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE FUNCTION public.crear_notificaciones_cierre(uuid,uuid,text,text,text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
CREATE FUNCTION public.crear_notificacion_aprobacion(uuid,uuid,text,text,text,uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
CREATE FUNCTION public.crear_notificacion_reapertura(uuid,uuid,text,text,text,uuid,text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.notificaciones TO authenticated,service_role;

CREATE TABLE public.invitaciones(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),grupo_id uuid NOT NULL,creado_por uuid,email text NOT NULL,nombre text NOT NULL,rol text NOT NULL,token text NOT NULL,expira_at timestamptz NOT NULL,usado boolean NOT NULL DEFAULT false);
ALTER TABLE public.invitaciones ENABLE ROW LEVEL SECURITY;
CREATE POLICY invitaciones_select ON public.invitaciones FOR SELECT TO authenticated USING(true);
CREATE POLICY invitaciones_insert ON public.invitaciones FOR INSERT TO authenticated WITH CHECK(true);
CREATE POLICY invitaciones_update ON public.invitaciones FOR UPDATE TO authenticated USING(true);
GRANT SELECT,INSERT,UPDATE,DELETE ON public.invitaciones TO authenticated,service_role;
ALTER ROLE service_role BYPASSRLS;

ALTER TABLE public.notificaciones ENABLE ROW LEVEL SECURITY;
CREATE POLICY fixture_notification_select ON public.notificaciones FOR SELECT TO authenticated USING(usuario_id=auth.uid());
CREATE POLICY fixture_notification_update ON public.notificaciones FOR UPDATE TO authenticated USING(usuario_id=auth.uid()) WITH CHECK(usuario_id=auth.uid());
INSERT INTO public.super_admins VALUES ('90000000-0000-0000-0000-000000000001');
CREATE TABLE public.plantillas_proveedor(id uuid PRIMARY KEY,contraparte_id uuid,config jsonb NOT NULL,reglas_tipos jsonb NOT NULL);
INSERT INTO public.plantillas_proveedor VALUES('83000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','{"tolerancia_importe":1}','[{"id":"pago","tipo_compania":["PAGO"],"tipo_contraparte":["PAGO"],"metodo_match":"importe_fecha","tolerancia_importe_override":0.01}]');
GRANT SELECT,UPDATE ON public.plantillas_proveedor TO service_role;
\ir legacy-trigger-fixture.sql
\ir historical-read-fixture.sql
-- Minimal synthetic Storage catalog, actual legacy permissive policy shape.
CREATE SCHEMA storage;
CREATE TABLE storage.objects(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),bucket_id text NOT NULL,name text NOT NULL,UNIQUE(bucket_id,name));
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON storage.objects TO anon,authenticated;
CREATE POLICY allow_read_assets ON storage.objects FOR SELECT TO anon,authenticated USING(bucket_id='assets');
CREATE POLICY allow_upload_assets ON storage.objects FOR INSERT TO anon,authenticated WITH CHECK(bucket_id='assets');
CREATE POLICY allow_update_assets ON storage.objects FOR UPDATE TO anon,authenticated USING(bucket_id='assets');
INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/logo.png'),('assets','20000000-0000-0000-0000-000000000002/logo.png');
\ir migration-package.sql
\if :{?d006_audit_hardening}
\ir ../d006/audit-hardening.sql
\endif
DO $verify$ BEGIN
 IF EXISTS(SELECT 1 FROM baseline_evidence b FULL JOIN public.conciliaciones c USING(id) WHERE b.payload IS DISTINCT FROM to_jsonb(c)) THEN RAISE EXCEPTION 'Historical header changed'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','INSERT') OR has_table_privilege('authenticated','public.notificaciones','INSERT') OR has_column_privilege('authenticated','public.invitaciones','rol','UPDATE') THEN RAISE EXCEPTION 'Direct write remains'; END IF;
 IF NOT has_function_privilege('service_role','public.d002_transicion_conciliacion(uuid,uuid,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Service grant missing'; END IF;
END $verify$;
SET ROLE service_role;
SELECT public.d002_transicion_conciliacion('70000000-0000-0000-0000-000000000099','10000000-0000-0000-0000-000000000001','cerrado_operativo','synthetic close');
SELECT public.d002_transicion_conciliacion('70000000-0000-0000-0000-000000000099','10000000-0000-0000-0000-000000000002','aprobado','synthetic approval');
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $verify$ BEGIN IF (public.cerrar_periodo('60000000-0000-0000-0000-000000000001')->>'ok') IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Closure failed'; END IF; END $verify$;
RESET ROLE;
DO $verify$ BEGIN
 IF (SELECT count(*) FROM public.notificaciones)<>2 OR (SELECT count(*) FROM public.firmas_conciliacion)<>2 OR (SELECT estado FROM public.periodos WHERE id='60000000-0000-0000-0000-000000000001')<>'cerrado' THEN RAISE EXCEPTION 'Integrated evidence missing'; END IF;
END $verify$;
DO $audit$ BEGIN IF (SELECT count(*) FROM public.audit_log WHERE accion='conciliacion_estado' AND entidad_id='70000000-0000-0000-0000-000000000099')<>2 OR (SELECT count(*) FROM public.audit_log WHERE accion='periodo_cerrado' AND entidad_id='60000000-0000-0000-0000-000000000001')<>1 THEN RAISE EXCEPTION 'Transactional audit evidence missing'; END IF; END $audit$;
SELECT 'D005 PASS: exact consolidated package preserves historical header and integrates transition, notifications, signatures and period closure' AS evidence;

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $verify$ BEGIN
 IF (SELECT count(*) FROM public.notificaciones)<>1 THEN RAISE EXCEPTION 'Active notification scope incorrect'; END IF;
END $verify$;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false);
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $verify$ BEGIN
 IF EXISTS(SELECT 1 FROM public.notificaciones) THEN RAISE EXCEPTION 'Suspended user retains notifications'; END IF;
 UPDATE public.notificaciones SET leida=true;
 IF FOUND THEN RAISE EXCEPTION 'Suspended user updated notifications'; END IF;
END $verify$;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',true);
RESET ROLE;
SELECT 'D005 PASS: restrictive notification RLS denies suspended session' AS evidence;

GRANT SELECT,INSERT,UPDATE ON public.periodos TO authenticated;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN
 BEGIN UPDATE public.periodos SET label='changed'; RAISE EXCEPTION 'Period identity changed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.periodos SET grupo_id='20000000-0000-0000-0000-000000000002'; RAISE EXCEPTION 'Period transferred'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF has_table_privilege('authenticated','public.periodos','DELETE') THEN RAISE EXCEPTION 'Period delete grant remains'; END IF;
END $test$;
RESET ROLE;
DO $test$ BEGIN
 BEGIN DELETE FROM public.periodos WHERE estado='cerrado'; RAISE EXCEPTION 'Closed period deleted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
SELECT 'D005 PASS: period identity and closed evidence preserved' AS evidence;

-- A migrated historical record remains readable but cannot be transitioned without an authorized remediation.
SET ROLE service_role;
DO $test$ BEGIN
 IF (SELECT count(*) FROM public.conciliaciones WHERE id IN ('70000000-0000-0000-0000-000000000097','70000000-0000-0000-0000-000000000098'))<>2 THEN RAISE EXCEPTION 'Historical records missing'; END IF;
 BEGIN
  PERFORM public.d002_transicion_conciliacion('70000000-0000-0000-0000-000000000097','10000000-0000-0000-0000-000000000001','cerrado_operativo','legacy test');
  RAISE EXCEPTION 'Null-period transition allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM public.d002_transicion_conciliacion('70000000-0000-0000-0000-000000000098','10000000-0000-0000-0000-000000000002','reabierto','legacy test');
  RAISE EXCEPTION 'Closed-period reopening allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
DO $test$ BEGIN
 IF EXISTS(SELECT 1 FROM baseline_evidence b LEFT JOIN public.conciliaciones c USING(id)
 WHERE b.id IN ('70000000-0000-0000-0000-000000000097','70000000-0000-0000-0000-000000000098') AND b.payload IS DISTINCT FROM to_jsonb(c)) THEN RAISE EXCEPTION 'Legacy header altered'; END IF;
 IF EXISTS(SELECT 1 FROM baseline_periods b LEFT JOIN public.periodos p USING(id) WHERE b.payload IS DISTINCT FROM to_jsonb(p)) THEN RAISE EXCEPTION 'Historical closed period altered'; END IF;
 IF (SELECT count(*) FROM public.firmas_conciliacion)<>2 OR (SELECT count(*) FROM public.notificaciones)<>2 THEN RAISE EXCEPTION 'Denied legacy transitions generated side effects'; END IF;
END $test$;
SELECT 'D005 PASS: synthetic null-period and closed-period records preserved with denied transitions' AS evidence;

-- Isolated transactional check, roll back all additional fixture rows.
BEGIN;
INSERT INTO public.periodos(id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado) VALUES ('60000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001','Enero 2027',2027,1,'2027-01-01','2027-01-31','abierto');
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado,resumen) VALUES ('70000000-0000-0000-0000-000000000096','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000003','finalizada','{}');
INSERT INTO public.movimientos(id,conciliacion_id,origen,importe_ars,importe_usd,moneda,estado_conciliacion)
VALUES ('80000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000096','compania',60,6,'ARS','conciliado'),
('80000000-0000-0000-0000-000000000002','70000000-0000-0000-0000-000000000096','compania',40,4,'ARS','conciliado'),
('80000000-0000-0000-0000-000000000003','70000000-0000-0000-0000-000000000096','contraparte',100,10,'ARS','conciliado');
DO $test$ BEGIN
 BEGIN
 INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado)
 VALUES ('70000000-0000-0000-0000-000000000096','N_a_1',ARRAY['80000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000002']::uuid[],'80000000-0000-0000-0000-000000000003',999,10,100,10,899,0,'aceptado');
 RAISE EXCEPTION 'Forged group accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $test$;
DO $test$ BEGIN
 UPDATE public.movimientos SET importe_ars=-60 WHERE id='80000000-0000-0000-0000-000000000001';
 BEGIN
 INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado)
VALUES ('70000000-0000-0000-0000-000000000096','N_a_1',ARRAY['80000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000002']::uuid[],'80000000-0000-0000-0000-000000000003',100,10,100,10,0,0,'aceptado');
 RAISE EXCEPTION 'Opposite-sign group accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 UPDATE public.movimientos SET importe_ars=60,moneda='USD' WHERE id='80000000-0000-0000-0000-000000000001';
 BEGIN
 INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado)
VALUES ('70000000-0000-0000-0000-000000000096','N_a_1',ARRAY['80000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000002']::uuid[],'80000000-0000-0000-0000-000000000003',100,10,100,10,0,0,'aceptado');
 RAISE EXCEPTION 'Cross-currency group accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 UPDATE public.movimientos SET moneda='ARS' WHERE id='80000000-0000-0000-0000-000000000001';
END $test$;
INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado)
VALUES ('70000000-0000-0000-0000-000000000096','N_a_1',ARRAY['80000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000002']::uuid[],'80000000-0000-0000-0000-000000000003',100,10,100,10,0,0,'aceptado');
DO $test$ BEGIN
 BEGIN
 INSERT INTO public.motor_decisiones(conciliacion_id,mov_compania_id,mov_contraparte_id,nivel_match,criterio,score_confianza,candidatos_evaluados)
 VALUES ('70000000-0000-0000-0000-000000000096','80000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000003',1,'synthetic',100,1);
 RAISE EXCEPTION 'Grouped movement reused';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $test$;
DO $test$ DECLARE r jsonb; BEGIN
 SELECT public.d005_rebuild_summary('70000000-0000-0000-0000-000000000096') INTO r;
 IF NOT r @> '{"conciliados":1,"coincidencias_individuales":0,"grupos_conciliados":1,"movimientos_conciliados":3,"pendientes_compania":0,"pendientes_contraparte":0,"saldo_compania_ars":100,"saldo_contraparte_ars":100}'::jsonb THEN RAISE EXCEPTION 'Grouped summary mismatch: %',r; END IF;
END $test$;
ROLLBACK;
SELECT 'D005 PASS: group amounts verified and individual overlap denied' AS evidence;

-- Exercise actual consolidated save RPC, not only the summary helper.
BEGIN;
INSERT INTO public.periodos(id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado)
VALUES('60000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001','Enero 2027',2027,1,'2027-01-01','2027-01-31','abierto');
SET ROLE service_role;
DO $test$
DECLARE
 rid uuid:='70000000-0000-0000-0000-000000000095';
 actor uuid:='10000000-0000-0000-0000-000000000001';
 h jsonb:='{"contraparte_id":"30000000-0000-0000-0000-000000000001","cuenta_proveedor_id":"50000000-0000-0000-0000-000000000001","periodo_id":"60000000-0000-0000-0000-000000000003","resumen":{"conciliados":999,"saldo_compania_ars":999999,"grupos_conciliados":88,"forged":true}}';
 a jsonb; m jsonb; g jsonb; r jsonb;
BEGIN
 a:=jsonb_build_array(
 jsonb_build_object('id','81000000-0000-0000-0000-000000000001','origen','compania','nombre_original','synthetic-a.xlsx','hash_sha256',repeat('a',64),'filas_detectadas',2,'filas_procesadas',2),
 jsonb_build_object('id','81000000-0000-0000-0000-000000000002','origen','contraparte','nombre_original','synthetic-b.xlsx','hash_sha256',repeat('b',64),'filas_detectadas',1,'filas_procesadas',1));
 m:='[
 {"id":"82000000-0000-0000-0000-000000000001","archivo_fuente_id":"81000000-0000-0000-0000-000000000001","origen":"compania","importe_ars":60,"importe_usd":6,"moneda":"ARS","estado_conciliacion":"conciliado","tipo_original":"PAGO","tipo_normalizado":"pago"},
 {"id":"82000000-0000-0000-0000-000000000002","archivo_fuente_id":"81000000-0000-0000-0000-000000000001","origen":"compania","importe_ars":40,"importe_usd":4,"moneda":"ARS","estado_conciliacion":"conciliado","tipo_original":"PAGO","tipo_normalizado":"pago"},
 {"id":"82000000-0000-0000-0000-000000000003","archivo_fuente_id":"81000000-0000-0000-0000-000000000002","origen":"contraparte","importe_ars":100,"importe_usd":10,"moneda":"ARS","estado_conciliacion":"conciliado","tipo_original":"PAGO","tipo_normalizado":"pago"}]';
 g:='[{"tipo":"N_a_1","movs_lado_n":["82000000-0000-0000-0000-000000000001","82000000-0000-0000-0000-000000000002"],"mov_lado_1":"82000000-0000-0000-0000-000000000003","total_lado_n_ars":100,"total_lado_n_usd":10,"importe_lado_1_ars":100,"importe_lado_1_usd":10,"diferencia_ars":0,"diferencia_usd":0}]';
 BEGIN
 PERFORM public.d002_guardar_conciliacion(rid,actor,h,a,m,'[]','[]');
 RAISE EXCEPTION 'Matched rows without evidence accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.conciliaciones WHERE id=rid) OR EXISTS(SELECT 1 FROM public.movimientos WHERE conciliacion_id=rid) OR EXISTS(SELECT 1 FROM public.archivos_fuente WHERE conciliacion_id=rid) THEN RAISE EXCEPTION 'Invalid save left partial evidence'; END IF;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(rid,actor,h,a,jsonb_set(m,'{2,importe_ars}','100.50'),jsonb_set(jsonb_set(g,'{0,importe_lado_1_ars}','100.50'),'{0,diferencia_ars}','-0.50'),'[]');
 RAISE EXCEPTION 'Rule override tolerance bypassed';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.conciliaciones WHERE id=rid) THEN RAISE EXCEPTION 'Tolerance rejection left partial save'; END IF;
 IF public.d002_guardar_conciliacion(rid,actor,h,a,m,g,'[]') IS DISTINCT FROM rid THEN RAISE EXCEPTION 'Save id mismatch'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.contrapartes cp JOIN public.conciliaciones c ON c.contraparte_id=cp.id WHERE c.id=rid AND cp.prox_conciliacion=(c.created_at+interval '1 month')::date AND cp.prox_alerta=(c.created_at+interval '7 days')::date) THEN RAISE EXCEPTION 'Legacy deadline trigger incompatible'; END IF;
 SELECT resumen INTO r FROM public.conciliaciones WHERE id=rid;
 IF r IS NULL OR r ? 'forged' OR NOT r @> '{"total_compania":2,"total_contraparte":1,"conciliados":1,"coincidencias_individuales":0,"grupos_conciliados":1,"movimientos_conciliados":3,"pendientes_compania":0,"pendientes_contraparte":0,"saldo_compania_ars":100,"saldo_contraparte_ars":100,"diferencia_final_ars":0}'::jsonb THEN RAISE EXCEPTION 'Client summary persisted or mismatch: %',r; END IF;
 IF (SELECT count(*) FROM public.movimientos WHERE conciliacion_id=rid)<>3 OR (SELECT count(*) FROM public.archivos_fuente WHERE conciliacion_id=rid)<>2 OR (SELECT count(*) FROM public.matches_agrupados WHERE conciliacion_id=rid)<>1 OR (SELECT count(*) FROM public.audit_log WHERE entidad_id=rid AND accion='conciliacion_creada')<>1 THEN RAISE EXCEPTION 'Save evidence incomplete'; END IF;
END $test$;
RESET ROLE;
ROLLBACK;
SELECT 'D005 PASS: actual consolidated save overrides forged client summary and preserves transactional evidence' AS evidence;

-- Read actual policy shape after migration, not a service-role bypass.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $read$ BEGIN
 IF (SELECT count(*) FROM public.conciliaciones)<>3 OR (SELECT count(*) FROM public.conciliaciones WHERE periodo_id IS NULL)<>1 OR (SELECT count(*) FROM public.firmas_conciliacion)<>2 OR (SELECT count(*) FROM public.conciliacion_historial)<>2 THEN RAISE EXCEPTION 'Authorized historical read incomplete'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','UPDATE') THEN RAISE EXCEPTION 'Historical direct write available'; END IF;
END $read$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',false);
DO $read$ BEGIN
 IF EXISTS(SELECT 1 FROM public.conciliaciones) OR EXISTS(SELECT 1 FROM public.firmas_conciliacion) OR EXISTS(SELECT 1 FROM public.conciliacion_historial) THEN RAISE EXCEPTION 'Cross-group historical read'; END IF;
END $read$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000005',false);
DO $read$ BEGIN
 IF EXISTS(SELECT 1 FROM public.conciliaciones) OR EXISTS(SELECT 1 FROM public.firmas_conciliacion) OR EXISTS(SELECT 1 FROM public.conciliacion_historial) THEN RAISE EXCEPTION 'Inactive historical read'; END IF;
END $read$;
RESET ROLE;
SELECT 'D005 PASS: authenticated historical read preserved and cross-group/inactive access denied' AS evidence;

-- All operations test RLS with grants still present, not a privilege-only denial.
BEGIN;
SET ROLE anon;
DO $assets$ BEGIN
 IF (SELECT count(*) FROM storage.objects)<>2 THEN RAISE EXCEPTION 'Public branding reads changed'; END IF;
 BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/bg.png'); RAISE EXCEPTION 'Anonymous upload allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE storage.objects SET name=name;
 IF FOUND THEN RAISE EXCEPTION 'Anonymous overwrite allowed'; END IF;
END $assets$;
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
DO $assets$ BEGIN
 BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/bg.png'); RAISE EXCEPTION 'Operator upload allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE storage.objects SET name=name; IF FOUND THEN RAISE EXCEPTION 'Operator overwrite allowed'; END IF;
END $assets$;
RESET ROLE;
UPDATE public.usuarios SET rol='admin' WHERE id='10000000-0000-0000-0000-000000000002';
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
DO $assets$ BEGIN
 INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/bg.png');
 INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/logo.png') ON CONFLICT(bucket_id,name) DO UPDATE SET name=excluded.name;
 BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000002/bg.png'); RAISE EXCEPTION 'Cross-group upload allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE storage.objects SET name=name WHERE name='20000000-0000-0000-0000-000000000002/logo.png';
 IF FOUND THEN RAISE EXCEPTION 'Cross-group overwrite allowed'; END IF;
 BEGIN UPDATE storage.objects SET name='20000000-0000-0000-0000-000000000002/bg.png' WHERE name='20000000-0000-0000-0000-000000000001/bg.png'; RAISE EXCEPTION 'Cross-group move allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $assets$;
RESET ROLE;
UPDATE public.usuarios SET activo=false WHERE id='10000000-0000-0000-0000-000000000002';
SET ROLE authenticated;
DO $assets$ BEGIN
 UPDATE storage.objects SET name=name;
 IF FOUND THEN RAISE EXCEPTION 'Inactive admin overwrite allowed'; END IF;
 BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('assets','20000000-0000-0000-0000-000000000001/new.png'); RAISE EXCEPTION 'Inactive admin upload allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $assets$;
RESET ROLE;
ROLLBACK;
SELECT 'D005 PASS: branding reads public; only active own-group admin upload/upsert; anonymous/operator/cross-group/inactive writes denied' AS evidence;
