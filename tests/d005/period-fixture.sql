-- Isolated PG fixture, not production data.
DO $guard$ BEGIN IF current_database()<>'d005_period_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $guard$;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $fn$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
CREATE TABLE public.periodos(id uuid PRIMARY KEY,grupo_id uuid,label text,estado text,updated_at timestamptz);
CREATE TABLE public.conciliaciones(id uuid PRIMARY KEY,periodo_id uuid REFERENCES public.periodos,estado text);
CREATE TABLE public.audit_log(grupo_id uuid,usuario_id uuid,accion text,entidad text,entidad_id uuid,metadata jsonb);
CREATE FUNCTION public.get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE AS $fn$ SELECT CASE WHEN auth.uid()='10000000-0000-0000-0000-000000000001' THEN '20000000-0000-0000-0000-000000000001'::uuid ELSE NULL END $fn$;
CREATE FUNCTION public.get_mi_rol() RETURNS text LANGUAGE sql STABLE AS $fn$ SELECT CASE WHEN public.get_mi_grupo_id() IS NOT NULL THEN 'supervisor' ELSE NULL END $fn$;
INSERT INTO public.periodos VALUES ('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Synthetic','abierto',now());
INSERT INTO public.conciliaciones VALUES ('40000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','finalizada');
GRANT SELECT,UPDATE ON public.periodos TO authenticated,service_role;
GRANT SELECT,INSERT,UPDATE ON public.conciliaciones TO service_role;
\ir period-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $test$ BEGIN
 IF (public.cerrar_periodo('30000000-0000-0000-0000-000000000001')->>'ok')::boolean THEN RAISE EXCEPTION 'Pending period closed'; END IF;
 BEGIN UPDATE public.periodos SET estado='cerrado'; RAISE EXCEPTION 'Direct status change succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
UPDATE public.conciliaciones SET estado='aprobado';
SET ROLE authenticated;
DO $test$ BEGIN IF NOT (public.cerrar_periodo('30000000-0000-0000-0000-000000000001')->>'ok')::boolean THEN RAISE EXCEPTION 'Approved period closure failed'; END IF; END $test$;
RESET ROLE;
SET ROLE service_role;
DO $test$ BEGIN
 BEGIN UPDATE public.conciliaciones SET estado='reabierto'; RAISE EXCEPTION 'Closed period reopening succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO public.conciliaciones VALUES ('40000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001','finalizada'); RAISE EXCEPTION 'Closed period insert succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
RESET ROLE;
DO $test$ BEGIN IF (SELECT count(*) FROM public.audit_log)<>1 OR (SELECT estado FROM public.periodos)<>'cerrado' THEN RAISE EXCEPTION 'Closure evidence missing'; END IF; END $test$;
SELECT 'D005 PASS: period closure requires approved reconciliations and blocks subsequent insert/reopen' AS evidence;
