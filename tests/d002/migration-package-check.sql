\set ON_ERROR_STOP on
-- Fresh synthetic database, existing schema fixture with broad client grants.
-- Disposable browser fixture only. The identical core schema and D002 candidates are used.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not disposable browser fixture database'; END IF; END $guard$;
-- One isolated database for the actual candidate save, transitions and safeguards.
\set ON_ERROR_STOP on
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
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
CREATE TEMP TABLE baseline_evidence AS SELECT id,to_jsonb(c) AS payload FROM public.conciliaciones c;

ALTER ROLE service_role BYPASSRLS;
\ir migration-package.sql
DO $verify$ BEGIN
 IF EXISTS(SELECT 1 FROM baseline_evidence b FULL JOIN public.conciliaciones c USING(id) WHERE b.payload IS DISTINCT FROM to_jsonb(c)) THEN RAISE EXCEPTION 'Historical header changed'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','INSERT') THEN RAISE EXCEPTION 'Direct write remains'; END IF;
 IF NOT has_function_privilege('service_role','public.d002_completar_primer_login(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Service grant missing'; END IF;
 IF has_function_privilege('authenticated','public.d002_completar_primer_login(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Client onboarding grant remains'; END IF;
END $verify$;
SELECT 'Exact migration package applied and verified in disposable schema' AS result;
