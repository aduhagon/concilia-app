-- D005 candidate after group write guard. Not for production.
BEGIN;
-- Existing sessions cannot use group-scoped RLS helpers after suspension.
CREATE OR REPLACE FUNCTION public.get_mi_grupo_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT u.grupo_id FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id
 WHERE u.id=auth.uid() AND u.activo IS TRUE AND g.activo IS TRUE
$fn$;
CREATE OR REPLACE FUNCTION public.get_mi_rol() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT u.rol FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id
 WHERE u.id=auth.uid() AND u.activo IS TRUE AND g.activo IS TRUE
$fn$;
REVOKE ALL ON FUNCTION public.get_mi_grupo_id(),public.get_mi_rol() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_mi_grupo_id(),public.get_mi_rol() TO authenticated;
-- Protect the group flag from direct client mutation; trusted administrative RPC
-- remains SECURITY DEFINER. No change to other group columns.
CREATE FUNCTION public.d005_guard_group_flag() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $fn$
BEGIN
 IF current_user IN ('anon','authenticated','service_role') AND NEW.activo IS DISTINCT FROM OLD.activo THEN
  RAISE EXCEPTION 'Group status requires administrative RPC' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $fn$;
CREATE TRIGGER d005_guard_group_flag BEFORE UPDATE OF activo ON public.grupos_trabajo FOR EACH ROW EXECUTE FUNCTION public.d005_guard_group_flag();
COMMIT;
