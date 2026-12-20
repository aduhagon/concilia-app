-- Disposable browser fixture only. The identical core schema and D002 candidates are used.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not disposable browser fixture database'; END IF; END $guard$;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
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
