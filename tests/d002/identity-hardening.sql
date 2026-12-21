-- Candidate for isolated testing only. Not a production migration.
BEGIN;
CREATE OR REPLACE FUNCTION public.get_mi_grupo_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT grupo_id FROM public.usuarios WHERE id = auth.uid() AND activo IS TRUE $$;
CREATE OR REPLACE FUNCTION public.get_mi_rol()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT rol FROM public.usuarios WHERE id = auth.uid() AND activo IS TRUE $$;
REVOKE EXECUTE ON FUNCTION public.get_mi_grupo_id(), public.get_mi_rol() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_mi_grupo_id(), public.get_mi_rol() TO authenticated;
DROP POLICY usuarios_insert ON public.usuarios;
CREATE POLICY usuarios_insert ON public.usuarios FOR INSERT TO authenticated
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin');
DROP POLICY usuarios_update ON public.usuarios;
CREATE POLICY usuarios_update ON public.usuarios FOR UPDATE TO authenticated
USING (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin')
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin');
DROP POLICY audit_log_insert ON public.audit_log;
CREATE POLICY audit_log_insert ON public.audit_log FOR INSERT TO authenticated
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND usuario_id = auth.uid());
COMMIT;
