-- Candidate after group-hardening. Not for production.
BEGIN;
CREATE FUNCTION public.d005_lock_group_enabled(p_group uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $lock$
DECLARE enabled boolean;
BEGIN
 IF current_setting('role',true)='authenticated' AND NOT EXISTS(SELECT 1 FROM public.usuarios WHERE id=auth.uid() AND grupo_id=p_group AND activo IS TRUE) THEN RETURN false; END IF;
 SELECT activo INTO enabled FROM public.grupos_trabajo WHERE id=p_group FOR SHARE;
 RETURN coalesce(enabled,false);
END $lock$;
REVOKE ALL ON FUNCTION public.d005_lock_group_enabled(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.d005_lock_group_enabled(uuid) TO authenticated,service_role;
CREATE FUNCTION public.d005_guard_suspended_user() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF TG_OP='UPDATE' AND NEW.grupo_id IS DISTINCT FROM OLD.grupo_id THEN
  RAISE EXCEPTION 'Profile group immutable' USING ERRCODE='42501';
 END IF;
 IF current_user IN ('anon','authenticated','service_role') THEN
  IF NOT public.d005_lock_group_enabled(NEW.grupo_id) THEN RAISE EXCEPTION 'Group suspended' USING ERRCODE='42501'; END IF;
  IF TG_OP='INSERT' THEN
   IF NEW.d005_suspendido_por_grupo IS DISTINCT FROM false THEN RAISE EXCEPTION 'Suspension marker protected' USING ERRCODE='42501'; END IF;
  ELSIF NEW.d005_suspendido_por_grupo IS DISTINCT FROM OLD.d005_suspendido_por_grupo THEN
   RAISE EXCEPTION 'Suspension marker protected' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_suspended_user BEFORE INSERT OR UPDATE ON public.usuarios FOR EACH ROW EXECUTE FUNCTION public.d005_guard_suspended_user();
REVOKE ALL ON FUNCTION public.d005_guard_suspended_user() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_guard_suspended_user() TO service_role;
COMMIT;
