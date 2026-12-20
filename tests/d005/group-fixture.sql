-- Run only after last-admin concurrency test in disposable DB.
DO $guard$ BEGIN IF current_database()<>'d005_admin_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $guard$;
ALTER TABLE public.grupos_trabajo ADD COLUMN activo boolean NOT NULL DEFAULT true;
\ir group-hardening.sql
\ir group-admin-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false);
DO $test$ BEGIN
 BEGIN PERFORM public.set_usuario_activo('10000000-0000-0000-0000-000000000001',true);
 RAISE EXCEPTION 'Unexpected suspended group activation';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
DO $test$ BEGIN
 IF EXISTS(SELECT 1 FROM public.usuarios WHERE activo) OR (SELECT count(*) FROM public.usuarios WHERE d005_suspendido_por_grupo)<>1 THEN RAISE EXCEPTION 'Suspension snapshot failed'; END IF;
END $test$;
SET ROLE authenticated;
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',true);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',true);
RESET ROLE;
DO $test$ BEGIN
 IF (SELECT count(*) FROM public.usuarios WHERE activo)<>1 OR EXISTS(SELECT 1 FROM public.usuarios WHERE d005_suspendido_por_grupo) OR EXISTS(SELECT 1 FROM public.usuarios WHERE id='10000000-0000-0000-0000-000000000001' AND activo) THEN RAISE EXCEPTION 'Reactivation changed individually disabled user'; END IF;
END $test$;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN
 BEGIN PERFORM public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false); RAISE EXCEPTION 'Unauthorized group operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
SELECT 'D005 PASS: repeat suspension and reactivation preserve individually disabled users' AS evidence;
