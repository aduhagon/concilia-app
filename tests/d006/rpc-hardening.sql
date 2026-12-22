-- Isolated candidate only. Apply after D005; not authorized for production.
BEGIN;
CREATE OR REPLACE FUNCTION public.escalar_reclamos_vencidos() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_count integer; v_group uuid;
BEGIN
 SELECT grupo_id INTO v_group FROM public.usuarios WHERE id=auth.uid() AND activo IS TRUE AND primer_login IS FALSE AND rol IN ('admin','supervisor');
 IF v_group IS NULL OR NOT public.d005_lock_group_enabled(v_group) THEN
  RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501';
 END IF;
 UPDATE public.reclamos SET escalado=true,escalado_fecha=now(),escalado_por=auth.uid(),
 prioridad=CASE prioridad WHEN 'baja' THEN 'normal' WHEN 'normal' THEN 'alta' ELSE 'critica' END,updated_at=now()
 WHERE grupo_id=v_group AND estado IN ('abierto','en_seguimiento') AND fecha_limite<CURRENT_DATE AND escalado=false;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 RETURN v_count;
END $$;
CREATE OR REPLACE FUNCTION public.d005_puede_invitar(p_grupo uuid,p_rol text,p_creador uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id
 WHERE u.id=p_creador AND u.id=auth.uid()
 AND u.grupo_id=p_grupo AND u.activo IS TRUE AND g.activo IS TRUE AND u.primer_login IS FALSE
 AND ((u.rol='supervisor' AND p_rol='operativo') OR (u.rol='admin' AND p_rol IN ('operativo','supervisor'))))
$$;
REVOKE ALL ON FUNCTION public.escalar_reclamos_vencidos(),public.d005_puede_invitar(uuid,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.escalar_reclamos_vencidos(),public.d005_puede_invitar(uuid,text,uuid) TO authenticated;
COMMIT;
