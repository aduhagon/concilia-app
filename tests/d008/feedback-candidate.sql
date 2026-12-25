-- Candidate only. Requires learning-candidate.sql; never execute in production without authorization.
BEGIN;
CREATE FUNCTION public.d008_registrar_feedback(
 p_actor uuid,p_cuenta uuid,p_contraparte uuid,p_anio integer,p_mes integer,
 p_evento uuid,p_ejecucion uuid,p_movimiento text,p_patron jsonb,p_causa text,p_decision text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $fn$
DECLARE g uuid; votos jsonb; coincidentes jsonb; n integer; causas integer; causa text; accion_evento text; meta jsonb;
BEGIN
 IF p_evento IS NULL OR p_ejecucion IS NULL OR p_movimiento IS NULL OR length(p_movimiento) NOT BETWEEN 1 AND 128
 OR p_decision IS NULL OR p_decision NOT IN ('aceptar','rechazar') OR p_patron IS NULL
 OR jsonb_typeof(p_patron)<>'object' OR p_patron->>'origen' IS NULL
 OR p_patron->>'origen' NOT IN ('compania','contraparte')
 OR coalesce(p_patron->>'moneda','') NOT IN ('ARS','USD')
 OR jsonb_typeof(p_patron->'tipo_original') IS DISTINCT FROM 'string'
 OR jsonb_typeof(p_patron->'tipo_normalizado') IS DISTINCT FROM 'string'
 OR length(btrim(p_patron->>'tipo_original')) NOT BETWEEN 1 AND 256
 OR length(btrim(p_patron->>'tipo_normalizado')) NOT BETWEEN 1 AND 256
 OR length(p_patron->>'tipo_original')>256 OR length(p_patron->>'tipo_normalizado')>256
 OR coalesce(p_patron->'signo_ars' IN ('-1'::jsonb,'0'::jsonb,'1'::jsonb),false) IS FALSE
 OR coalesce(p_patron->'signo_usd' IN ('-1'::jsonb,'0'::jsonb,'1'::jsonb),false) IS FALSE
 OR (p_patron->'signo_ars'='0'::jsonb AND p_patron->'signo_usd'='0'::jsonb)
 OR p_causa IS NULL
 OR NOT ((p_patron->>'origen'='compania' AND p_causa IN ('posterior_contraparte','no_contraparte'))
 OR (p_patron->>'origen'='contraparte' AND p_causa IN ('posterior_msu','pendiente_msu'))) THEN
  RAISE EXCEPTION 'Invalid feedback' USING ERRCODE='22023';
 END IF;
 -- Lock the authorized scope for the transaction; do not trust caller-supplied group.
 SELECT u.grupo_id INTO g FROM public.usuarios u
 JOIN public.grupos_trabajo gt ON gt.id=u.grupo_id
 JOIN public.cuentas_proveedor a ON a.id=p_cuenta
 JOIN public.contrapartes cp ON cp.id=a.contraparte_id AND cp.id=p_contraparte AND cp.grupo_id=u.grupo_id
 JOIN public.sociedades s ON s.id=a.sociedad_id AND s.grupo_id=u.grupo_id
 WHERE u.id=p_actor AND u.activo IS TRUE AND u.primer_login IS FALSE AND gt.activo IS TRUE
 AND u.rol IN ('operativo','supervisor','admin') AND a.activo IS TRUE AND cp.activo IS TRUE AND s.activo IS TRUE
 FOR SHARE OF u,gt,a,cp,s;
 IF g IS NULL THEN RAISE EXCEPTION 'Scope denied' USING ERRCODE='42501'; END IF;
 votos:=public.d008_votos_clasificacion(p_actor,p_cuenta,p_contraparte,p_anio,p_mes);
 SELECT count(DISTINCT v->>'periodo'),count(DISTINCT v->>'causa'),min(v->>'causa'),
  coalesce(jsonb_agg(v ORDER BY (v->>'periodo')::int,v->>'causa'),'[]'::jsonb)
 INTO n,causas,causa,coincidentes
 FROM jsonb_array_elements(votos) v WHERE (v-'periodo'-'causa')=p_patron;
 IF n<3 OR causas<>1 OR causa IS DISTINCT FROM p_causa THEN
  RAISE EXCEPTION 'Suggestion no longer supported' USING ERRCODE='22023';
 END IF;
 accion_evento:=CASE WHEN p_decision='aceptar' THEN 'aprendizaje_intencion_aceptar' ELSE 'aprendizaje_intencion_rechazar' END;
 meta:=jsonb_build_object('version','D008.1','cuenta',p_cuenta,'contraparte',p_contraparte,'anio',p_anio,'mes',p_mes,
  'movimiento_hash',encode(sha256(convert_to(p_movimiento,'UTF8')),'hex'),
  'patron_hash',encode(sha256(convert_to(p_patron::text,'UTF8')),'hex'),
  'evidencia_hash',encode(sha256(convert_to(coincidentes::text,'UTF8')),'hex'),
  'causa',causa,'periodos',n,'confianza_observada',100,'naturaleza','intencion_borrador_no_aprobacion');
 INSERT INTO public.audit_log(id,usuario_id,grupo_id,accion,entidad,entidad_id,metadata)
 VALUES(p_evento,p_actor,g,accion_evento,'aprendizaje_borrador',p_ejecucion,meta)
 ON CONFLICT(id) DO NOTHING;
 -- Idempotency for retried same event, not for a different actor, scope, decision or evidence.
 IF NOT EXISTS(SELECT 1 FROM public.audit_log l WHERE l.id=p_evento AND l.usuario_id=p_actor AND l.grupo_id=g
 AND l.accion=accion_evento AND l.entidad='aprendizaje_borrador' AND l.entidad_id=p_ejecucion AND l.metadata=meta) THEN
  RAISE EXCEPTION 'Feedback event conflict' USING ERRCODE='23505';
 END IF;
 RETURN p_evento;
END $fn$;
REVOKE ALL ON FUNCTION public.d008_registrar_feedback(uuid,uuid,uuid,integer,integer,uuid,uuid,text,jsonb,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d008_registrar_feedback(uuid,uuid,uuid,integer,integer,uuid,uuid,text,jsonb,text,text) TO service_role;
COMMIT;
