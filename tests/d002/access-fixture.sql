\set ON_ERROR_STOP on
-- Fresh synthetic database, existing schema fixture with broad client grants.
-- Disposable browser fixture only. The identical core schema and D002 candidates are used.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not disposable browser fixture database'; END IF; END $guard$;
-- One isolated database for the actual candidate save, transitions and safeguards.
\set ON_ERROR_STOP on
\ir schema-shape.sql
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
\ir real-schema-guard.sql
\ir save-candidate.sql
\ir transition-candidate.sql

CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE TABLE public.reclamos(id uuid PRIMARY KEY,grupo_id uuid,estado text,fecha_limite date,escalado boolean,escalado_fecha timestamptz,escalado_por uuid,prioridad text,updated_at timestamptz);
INSERT INTO reclamos(id,grupo_id,estado,fecha_limite,escalado,prioridad) VALUES
('a0000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','abierto',current_date-1,false,'baja'),
('a0000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','abierto',current_date-1,false,'baja');
\ir access-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['conciliaciones','movimientos','archivos_fuente','matches_agrupados','motor_decisiones','firmas_conciliacion','conciliacion_historial'] LOOP
 IF has_table_privilege(current_user,'public.'||t,'INSERT') OR has_table_privilege(current_user,'public.'||t,'UPDATE') OR has_table_privilege(current_user,'public.'||t,'DELETE') THEN RAISE EXCEPTION 'Direct write grant remains %',t; END IF;
 END LOOP;
 BEGIN PERFORM public.escalar_reclamos_vencidos(); RAISE EXCEPTION 'Operator escalation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.d002_completar_primer_login('10000000-0000-0000-0000-000000000004'); RAISE EXCEPTION 'Client onboarding bypass'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $$ BEGIN IF public.escalar_reclamos_vencidos()<>1 THEN RAISE EXCEPTION 'Wrong scope'; END IF; IF public.escalar_reclamos_vencidos()<>0 THEN RAISE EXCEPTION 'Repeated escalation'; END IF; END $$;
RESET ROLE;
DO $$ BEGIN IF (SELECT count(*) FROM reclamos WHERE escalado)<>1 OR EXISTS(SELECT 1 FROM reclamos WHERE grupo_id='20000000-0000-0000-0000-000000000002' AND escalado) THEN RAISE EXCEPTION 'Cross group mutation'; END IF; END $$;
SET ROLE service_role;
SELECT public.d002_completar_primer_login('10000000-0000-0000-0000-000000000004');
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM usuarios WHERE id='10000000-0000-0000-0000-000000000004' AND primer_login) THEN RAISE EXCEPTION 'Onboarding incomplete'; END IF;
 BEGIN PERFORM public.d002_completar_primer_login('10000000-0000-0000-0000-000000000005'); RAISE EXCEPTION 'Inactive onboarding allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'Access candidate: direct writes denied, scoped escalation, trusted onboarding' AS result;
