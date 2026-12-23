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
-- Preserve result signatures and group-wide table visibility; restrict dashboard RPCs.
CREATE OR REPLACE FUNCTION public.get_cuentas_operativo(p_usuario_id uuid)
RETURNS TABLE(id uuid,nombre text,cuit text,categoria text,sociedad text,prox_conciliacion date,prox_alerta date,ultima_id uuid,ultima_periodo_label text,ultima_diferencia_ars numeric,ultima_created_at timestamptz,ultima_saldo_compania numeric,ultima_estado text,total_conciliaciones bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT c.id,c.nombre,c.cuit,c.categoria,c.sociedad,c.prox_conciliacion,c.prox_alerta,
 uc.id,uc.periodo_label,uc.diferencia_final_ars,uc.created_at,uc.saldo_final_compania_ars,uc.estado,coalesce(tc.total,0)
 FROM public.contrapartes c
 LEFT JOIN LATERAL (SELECT id,periodo_label,diferencia_final_ars,created_at,saldo_final_compania_ars,estado FROM public.conciliaciones WHERE contraparte_id=c.id ORDER BY created_at DESC LIMIT 1) uc ON true
 LEFT JOIN (SELECT contraparte_id,count(*) total FROM public.conciliaciones GROUP BY contraparte_id) tc ON tc.contraparte_id=c.id
 WHERE c.conciliador_id=p_usuario_id AND p_usuario_id=auth.uid() AND public.get_mi_rol()='operativo'
 AND c.activo=true AND c.grupo_id=public.get_mi_grupo_id() ORDER BY c.nombre
$$;
CREATE OR REPLACE FUNCTION public.get_cuentas_supervision()
RETURNS TABLE(id uuid,nombre text,cuit text,tipo text,categoria text,sociedad text,activo boolean,prox_conciliacion date,prox_alerta date,ultima_id uuid,ultima_created_at timestamptz,ultima_diferencia_ars numeric,ultima_estado text,total_conciliaciones bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT c.id,c.nombre,c.cuit,c.tipo,c.categoria,c.sociedad,c.activo,c.prox_conciliacion,c.prox_alerta,
 uc.id,uc.created_at,uc.diferencia_final_ars,uc.estado,coalesce(tc.total,0)
 FROM public.contrapartes c
 LEFT JOIN LATERAL (SELECT id,created_at,diferencia_final_ars,estado FROM public.conciliaciones WHERE contraparte_id=c.id ORDER BY created_at DESC LIMIT 1) uc ON true
 LEFT JOIN (SELECT contraparte_id,count(*) total FROM public.conciliaciones GROUP BY contraparte_id) tc ON tc.contraparte_id=c.id
 WHERE c.activo=true AND c.grupo_id=public.get_mi_grupo_id() AND public.get_mi_rol() IN ('admin','supervisor') ORDER BY c.nombre
$$;
REVOKE ALL ON FUNCTION public.get_cuentas_operativo(uuid),public.get_cuentas_supervision() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_cuentas_operativo(uuid),public.get_cuentas_supervision() TO authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.audit_log FROM PUBLIC, anon, authenticated;

COMMIT;
