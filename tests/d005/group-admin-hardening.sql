-- D005 candidate, after D002; never apply directly to production.
BEGIN;
CREATE OR REPLACE FUNCTION public.set_usuario_activo(p_usuario_id uuid,p_activo boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE g uuid; target public.usuarios%ROWTYPE;
BEGIN
 IF public.es_super_admin() IS DISTINCT FROM true OR p_activo IS NULL THEN RAISE EXCEPTION 'Unauthorized' USING ERRCODE='42501'; END IF;
 SELECT grupo_id INTO g FROM public.usuarios WHERE id=p_usuario_id;
 IF g IS NULL THEN RAISE EXCEPTION 'Unknown user' USING ERRCODE='42501'; END IF;
 -- Serialize administrative decisions for this organization before locking users.
 PERFORM 1 FROM public.grupos_trabajo WHERE id=g AND activo IS TRUE FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Group unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO target FROM public.usuarios WHERE id=p_usuario_id AND grupo_id=g FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'User changed group' USING ERRCODE='42501'; END IF;
 IF NOT p_activo AND target.rol='admin' AND target.activo IS TRUE AND NOT EXISTS(
 SELECT 1 FROM public.usuarios WHERE grupo_id=g AND rol='admin' AND activo IS TRUE AND id<>p_usuario_id
 ) THEN RAISE EXCEPTION 'Cannot disable last active administrator' USING ERRCODE='42501'; END IF;
 UPDATE public.usuarios SET activo=p_activo,updated_at=now() WHERE id=p_usuario_id AND grupo_id=g;
END $$;
REVOKE ALL ON FUNCTION public.set_usuario_activo(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_usuario_activo(uuid,boolean) TO authenticated;
COMMIT;
