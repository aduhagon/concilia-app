-- Candidate, not deployable until full schema and UI regression.
BEGIN;
CREATE FUNCTION public.d002_evidence_hash(p_id uuid) RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $hash$
 SELECT encode(sha256(convert_to(jsonb_build_object(
 'version',1,'cabecera',to_jsonb(c),
 'movimientos',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.movimientos x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'archivos_fuente',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.archivos_fuente x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'matches_agrupados',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.matches_agrupados x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'motor_decisiones',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.motor_decisiones x WHERE x.conciliacion_id=c.id),'[]'::jsonb)
 )::text,'UTF8')),'hex') FROM public.conciliaciones c WHERE c.id=p_id
$hash$;
REVOKE ALL ON FUNCTION public.d002_evidence_hash(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_evidence_hash(uuid) TO service_role;
CREATE FUNCTION public.d002_transicion_conciliacion(p_id uuid,p_actor uuid,p_accion text,p_observacion text)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE r public.conciliaciones%ROWTYPE; u public.usuarios%ROWTYPE; g uuid; h text; ts timestamptz := clock_timestamp();
BEGIN
 SELECT * INTO u FROM public.usuarios WHERE id=p_actor AND activo IS TRUE AND primer_login IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Inactive actor' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM public.conciliaciones WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown reconciliation' USING ERRCODE='42501'; END IF;
 SELECT grupo_id INTO g FROM public.contrapartes WHERE id=r.contraparte_id FOR SHARE;
 IF g IS NULL OR g IS DISTINCT FROM u.grupo_id THEN RAISE EXCEPTION 'Scope denied' USING ERRCODE='42501'; END IF;
 IF p_accion='cerrado_operativo' AND r.estado IN ('finalizada','reabierto') AND u.rol IN ('operativo','supervisor','admin') THEN
 UPDATE public.conciliaciones SET estado=p_accion,cerrado_por=p_actor,cerrado_fecha=ts,observacion_cierre=p_observacion WHERE id=p_id;
 ELSIF p_accion='aprobado' AND r.estado='cerrado_operativo' AND u.rol IN ('supervisor','admin') AND r.usuario_id IS NOT NULL AND r.cerrado_por IS NOT NULL AND p_actor<>r.usuario_id AND p_actor<>r.cerrado_por THEN
 UPDATE public.conciliaciones SET estado=p_accion,aprobado_por=p_actor::text,aprobado_fecha=ts::date,observacion_aprobacion=p_observacion WHERE id=p_id;
 ELSIF p_accion='reabierto' AND r.estado IN ('aprobado','cerrado_operativo') AND u.rol IN ('supervisor','admin') AND length(btrim(coalesce(p_observacion,'')))>0 THEN
 UPDATE public.conciliaciones SET estado=p_accion,reabierto_por=p_actor,reabierto_fecha=ts,aprobado_por=NULL,aprobado_fecha=NULL,cerrado_por=NULL,cerrado_fecha=NULL WHERE id=p_id;
 ELSE
 RAISE EXCEPTION 'Transition denied' USING ERRCODE='42501';
 END IF;
 SELECT public.d002_evidence_hash(p_id) INTO h;
 IF p_accion <> 'reabierto' THEN
 INSERT INTO public.firmas_conciliacion(conciliacion_id,usuario_id,tipo_firma,hash_contenido,firmado_en,password_verified)
 VALUES(p_id,p_actor,CASE WHEN p_accion='aprobado' THEN 'aprobacion_supervisor' ELSE 'cierre_operativo' END,h,ts,true);
 END IF;
 INSERT INTO public.conciliacion_historial(conciliacion_id,usuario_id,estado_anterior,estado_nuevo,accion,observacion,created_at)
 VALUES(p_id,p_actor,r.estado,p_accion,p_accion,p_observacion,ts);
 INSERT INTO public.audit_log(usuario_id,grupo_id,accion,entidad,entidad_id,metadata,created_at)
 VALUES(p_actor,g,'conciliacion_estado','conciliaciones',p_id,jsonb_build_object('anterior',r.estado,'nuevo',p_accion),ts);
END $$;
REVOKE ALL ON FUNCTION public.d002_transicion_conciliacion(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_transicion_conciliacion(uuid,uuid,text,text) TO service_role;
COMMIT;
