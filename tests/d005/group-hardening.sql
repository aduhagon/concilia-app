-- D005 candidate: preserve individually disabled users across group suspension.
-- Apply only after D002 and D005 admin hardening. Not production-ready.
BEGIN;
ALTER TABLE public.usuarios ADD COLUMN d005_suspendido_por_grupo boolean NOT NULL DEFAULT false;
CREATE OR REPLACE FUNCTION public.set_grupo_activo(p_grupo_id uuid,p_activo boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $group$
DECLARE actual boolean;
BEGIN
 IF public.es_super_admin() IS DISTINCT FROM true OR p_activo IS NULL THEN RAISE EXCEPTION 'Unauthorized' USING ERRCODE='42501'; END IF;
 SELECT activo INTO actual FROM public.grupos_trabajo WHERE id=p_grupo_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown group' USING ERRCODE='42501'; END IF;
 IF actual IS NOT DISTINCT FROM p_activo THEN RETURN; END IF;
 IF NOT p_activo THEN
 UPDATE public.usuarios SET d005_suspendido_por_grupo=activo,activo=false,updated_at=now() WHERE grupo_id=p_grupo_id;
 ELSE
 UPDATE public.usuarios SET activo=d005_suspendido_por_grupo,d005_suspendido_por_grupo=false,updated_at=now() WHERE grupo_id=p_grupo_id;
 END IF;
 UPDATE public.grupos_trabajo SET activo=p_activo WHERE id=p_grupo_id;
END $group$;
REVOKE ALL ON FUNCTION public.set_grupo_activo(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_grupo_activo(uuid,boolean) TO authenticated;
COMMIT;
