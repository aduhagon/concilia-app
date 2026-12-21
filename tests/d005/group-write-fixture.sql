DO $guard$ BEGIN IF current_database()<>'d005_admin_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $guard$;
DO $roles$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF; END $roles$;
GRANT SELECT,INSERT,UPDATE ON public.usuarios TO authenticated,service_role;
\ir group-write-guard.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN
 BEGIN UPDATE public.usuarios SET d005_suspendido_por_grupo=true WHERE activo; RAISE EXCEPTION 'Marker mutation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false);
RESET ROLE;
SET ROLE service_role;
DO $test$ BEGIN
 BEGIN UPDATE public.usuarios SET activo=true; RAISE EXCEPTION 'Suspended profile activated'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO public.usuarios(id,grupo_id,rol,activo) VALUES('10000000-0000-0000-0000-000000000099','20000000-0000-0000-0000-000000000001','operativo',true); RAISE EXCEPTION 'Suspended profile inserted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
SET ROLE authenticated;
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',true);
RESET ROLE;
DO $test$ BEGIN IF (SELECT count(*) FROM public.usuarios WHERE activo)<>1 THEN RAISE EXCEPTION 'Restore failed'; END IF; END $test$;
SELECT 'D005 PASS: suspended profile writes and marker changes denied' AS evidence;
