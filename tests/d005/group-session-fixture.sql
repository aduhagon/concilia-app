DO $guard$ BEGIN IF current_database()<>'d005_admin_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $guard$;
GRANT SELECT,UPDATE ON public.grupos_trabajo TO authenticated,service_role;
\ir group-session-guard.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN
 IF public.get_mi_grupo_id() IS NULL OR public.get_mi_rol() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Active session denied'; END IF;
 BEGIN UPDATE public.grupos_trabajo SET activo=false; RAISE EXCEPTION 'Direct group suspension succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',false);
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN
 IF public.get_mi_grupo_id() IS NOT NULL OR public.get_mi_rol() IS NOT NULL THEN RAISE EXCEPTION 'Suspended session retained group scope'; END IF;
END $test$;
RESET ROLE;
SET ROLE service_role;
DO $test$ BEGIN
 BEGIN UPDATE public.grupos_trabajo SET activo=true; RAISE EXCEPTION 'Direct group reactivation succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT public.set_grupo_activo('20000000-0000-0000-0000-000000000001',true);
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
DO $test$ BEGIN IF public.get_mi_rol() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Active user not restored'; END IF; END $test$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $test$ BEGIN IF public.get_mi_rol() IS NOT NULL THEN RAISE EXCEPTION 'Inactive user restored'; END IF; END $test$;
RESET ROLE;
SELECT 'D005 PASS: existing session group scope and direct group flag mutation guarded' AS evidence;
