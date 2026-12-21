-- Candidate only. No production execution.
BEGIN;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.conciliaciones,public.movimientos,public.archivos_fuente,public.matches_agrupados,public.motor_decisiones,public.firmas_conciliacion,public.conciliacion_historial FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.d002_completar_primer_login(p_actor uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 UPDATE public.usuarios SET primer_login=false,updated_at=now() WHERE id=p_actor AND activo IS TRUE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.d002_completar_primer_login(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_completar_primer_login(uuid) TO service_role;
CREATE OR REPLACE FUNCTION public.escalar_reclamos_vencidos() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_count integer; v_group uuid;
BEGIN
 SELECT grupo_id INTO v_group FROM public.usuarios WHERE id=auth.uid() AND activo IS TRUE AND primer_login IS FALSE AND rol IN ('admin','supervisor');
 IF v_group IS NULL THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
 UPDATE public.reclamos SET escalado=true,escalado_fecha=now(),escalado_por=auth.uid(),
 prioridad=CASE prioridad WHEN 'baja' THEN 'normal' WHEN 'normal' THEN 'alta' ELSE 'critica' END,updated_at=now()
 WHERE grupo_id=v_group AND estado IN ('abierto','en_seguimiento') AND fecha_limite<CURRENT_DATE AND escalado=false;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 RETURN v_count;
END $$;
REVOKE ALL ON FUNCTION public.escalar_reclamos_vencidos() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.escalar_reclamos_vencidos() TO authenticated;
COMMIT;
