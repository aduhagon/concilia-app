-- D002 consolidated candidate. NOT authorized for production.
BEGIN;
-- Candidate for isolated testing only. Not a production migration.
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


-- Candidate only. Requires integration with authorized server-side reopening.
CREATE FUNCTION public.d002_guard_header() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE protected_states text[] := ARRAY['cerrado_operativo','aprobado','reabierto'];
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.estado=ANY(protected_states) THEN
     RAISE EXCEPTION 'Direct protected state insertion denied' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN
   IF OLD.estado IN ('cerrado_operativo','aprobado') THEN
     RAISE EXCEPTION 'Signed reconciliation immutable' USING ERRCODE='42501';
   END IF;
   RETURN OLD;
 END IF;
 IF OLD.estado IN ('cerrado_operativo','aprobado')
    OR (NEW.estado IS DISTINCT FROM OLD.estado AND NEW.estado=ANY(protected_states)) THEN
   IF current_user='service_role' THEN
     IF OLD.estado IN ('finalizada','reabierto') AND NEW.estado='cerrado_operativo'
        AND NEW.cerrado_por IS NOT NULL AND NEW.cerrado_fecha IS NOT NULL THEN
       RETURN NEW;
     ELSIF OLD.estado='cerrado_operativo' AND NEW.estado='aprobado'
        AND NEW.aprobado_por IS NOT NULL AND NEW.aprobado_fecha IS NOT NULL THEN
       RETURN NEW;
     ELSIF OLD.estado IN ('aprobado','cerrado_operativo') AND NEW.estado='reabierto'
        AND NEW.reabierto_por IS NOT NULL AND NEW.reabierto_fecha IS NOT NULL
        AND NEW.aprobado_por IS NULL AND NEW.aprobado_fecha IS NULL
        AND NEW.cerrado_por IS NULL AND NEW.cerrado_fecha IS NULL THEN
       RETURN NEW;
     END IF;
   END IF;
   RAISE EXCEPTION 'Protected transition or signed header mutation denied' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER d002_guard_header BEFORE INSERT OR UPDATE OR DELETE ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.d002_guard_header();
CREATE FUNCTION public.d002_guard_child() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE parent_id uuid; parent_state text;
BEGIN
 FOR parent_id IN SELECT DISTINCT x FROM unnest(ARRAY[
 CASE WHEN TG_OP <> 'INSERT' THEN OLD.conciliacion_id END,
 CASE WHEN TG_OP <> 'DELETE' THEN NEW.conciliacion_id END
 ]) AS t(x) WHERE x IS NOT NULL ORDER BY x LOOP
 SELECT estado INTO parent_state FROM public.conciliaciones WHERE id=parent_id FOR UPDATE;
 IF NOT FOUND OR parent_state IS NULL OR parent_state IN ('cerrado_operativo','aprobado') THEN RAISE EXCEPTION 'Evidence mutation denied' USING ERRCODE='42501'; END IF;
 END LOOP;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 EXECUTE format('CREATE TRIGGER d002_guard_child BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.d002_guard_child()',t);
 END LOOP;
END $$;
-- Signature and history insertion must move to a trusted transactional path before release.
REVOKE INSERT,UPDATE,DELETE ON public.firmas_conciliacion,public.conciliacion_historial FROM anon,authenticated;


-- D002 candidate: not a production migration. Requires isolated full-schema tests.
CREATE FUNCTION public.d002_guardar_conciliacion(p_id uuid,p_actor uuid,p_header jsonb,p_archivos jsonb,p_movimientos jsonb,p_agrupaciones jsonb,p_decisiones jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $save$
DECLARE u public.usuarios%ROWTYPE; h public.conciliaciones%ROWTYPE;
 a public.archivos_fuente%ROWTYPE; m public.movimientos%ROWTYPE;
 g public.matches_agrupados%ROWTYPE; d public.motor_decisiones%ROWTYPE;
 cp uuid; per uuid; item jsonb; ids uuid[] := ARRAY[]::uuid[];
BEGIN
 IF p_id IS NULL OR p_actor IS NULL OR jsonb_typeof(p_header) IS DISTINCT FROM 'object'
 OR jsonb_typeof(p_archivos) IS DISTINCT FROM 'array' OR jsonb_typeof(p_movimientos) IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_agrupaciones) IS DISTINCT FROM 'array' OR jsonb_typeof(p_decisiones) IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'Invalid payload' USING ERRCODE='22023'; END IF;
 SELECT * INTO u FROM public.usuarios WHERE id=p_actor AND activo AND NOT primer_login FOR SHARE;
 IF NOT FOUND OR u.rol NOT IN ('operativo','supervisor','admin') THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
 h := jsonb_populate_record(NULL::public.conciliaciones,p_header);
 -- The existing AFTER INSERT trigger updates this counterparty. Acquire the exclusive non-key lock
 -- up front to prevent shared-to-update lock upgrades from deadlocking concurrent saves.
 SELECT id INTO cp FROM public.contrapartes WHERE id=h.contraparte_id AND grupo_id=u.grupo_id AND activo FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Counterparty denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.cuentas_proveedor c JOIN public.sociedades s ON s.id=c.sociedad_id
 WHERE c.id=h.cuenta_proveedor_id AND c.contraparte_id=cp AND c.activo AND s.grupo_id=u.grupo_id FOR SHARE OF c,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'Account denied' USING ERRCODE='42501'; END IF;
 SELECT id INTO per FROM public.periodos WHERE id=h.periodo_id AND grupo_id=u.grupo_id AND estado='abierto' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Period denied' USING ERRCODE='42501'; END IF;
 IF jsonb_array_length(p_archivos)<>2 OR
 (SELECT count(DISTINCT x->>'origen') FROM jsonb_array_elements(p_archivos) x)<>2
 THEN RAISE EXCEPTION 'Two source files required' USING ERRCODE='22023'; END IF;
 INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,periodo_label,estado,resumen,
 saldo_inicial_compania_ars,saldo_inicial_compania_usd,saldo_inicial_contraparte_ars,saldo_inicial_contraparte_usd,
 saldo_final_compania_ars,saldo_final_compania_usd,saldo_final_contraparte_ars,saldo_final_contraparte_usd,
 tc_cierre,diferencia_final_ars,ajustes_manuales,clasificacion_pendientes)
 SELECT p_id,p_actor,cp,h.cuenta_proveedor_id,per,p.label,'finalizada',h.resumen,
 h.saldo_inicial_compania_ars,h.saldo_inicial_compania_usd,h.saldo_inicial_contraparte_ars,h.saldo_inicial_contraparte_usd,
 h.saldo_final_compania_ars,h.saldo_final_compania_usd,h.saldo_final_contraparte_ars,h.saldo_final_contraparte_usd,
 h.tc_cierre,h.diferencia_final_ars,h.ajustes_manuales,h.clasificacion_pendientes FROM public.periodos p WHERE p.id=per;
 FOR item IN SELECT value FROM jsonb_array_elements(p_archivos) LOOP
 a := jsonb_populate_record(NULL::public.archivos_fuente,item);
 IF a.id IS NULL OR a.hash_sha256 IS NULL OR a.hash_sha256 !~ '^[0-9a-fA-F]{64}$' OR a.origen NOT IN ('compania','contraparte')
 OR a.filas_detectadas IS NULL OR a.filas_procesadas IS NULL OR a.filas_procesadas<0 OR a.filas_procesadas>a.filas_detectadas THEN
 RAISE EXCEPTION 'Invalid source evidence' USING ERRCODE='22023'; END IF;
 INSERT INTO public.archivos_fuente(id,conciliacion_id,usuario_id,origen,nombre_original,hash_sha256,filas_detectadas,filas_procesadas)
 VALUES(a.id,p_id,p_actor,a.origen,a.nombre_original,lower(a.hash_sha256),a.filas_detectadas,a.filas_procesadas);
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(p_movimientos) LOOP
 m := jsonb_populate_record(NULL::public.movimientos,item);
 IF m.id IS NULL OR NOT EXISTS(SELECT 1 FROM public.archivos_fuente f WHERE f.id=m.archivo_fuente_id AND f.conciliacion_id=p_id AND f.origen=m.origen)
 THEN RAISE EXCEPTION 'Invalid movement source' USING ERRCODE='22023'; END IF;
 INSERT INTO public.movimientos(id,conciliacion_id,archivo_fuente_id,fila_origen,origen,fecha,tipo_original,tipo_normalizado,comprobante_raw,clave_calculada,importe_ars,importe_usd,moneda,descripcion,estado_conciliacion)
 VALUES(m.id,p_id,m.archivo_fuente_id,m.fila_origen,m.origen,m.fecha,m.tipo_original,m.tipo_normalizado,m.comprobante_raw,m.clave_calculada,m.importe_ars,m.importe_usd,m.moneda,m.descripcion,m.estado_conciliacion);
 END LOOP;
 -- Source counts are claims from the client; reconcile them against the persisted rows.
 IF EXISTS (
  SELECT 1 FROM public.archivos_fuente f
  LEFT JOIN (SELECT archivo_fuente_id,count(*) AS cantidad FROM public.movimientos
             WHERE conciliacion_id=p_id GROUP BY archivo_fuente_id) v ON v.archivo_fuente_id=f.id
  WHERE f.conciliacion_id=p_id AND f.filas_procesadas IS DISTINCT FROM coalesce(v.cantidad,0)
 ) THEN RAISE EXCEPTION 'Source processed row count mismatch' USING ERRCODE='22023'; END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(p_agrupaciones) LOOP
 g := jsonb_populate_record(NULL::public.matches_agrupados,item);
 IF g.mov_lado_1 IS NULL OR coalesce(cardinality(g.movs_lado_n),0)=0 OR
 EXISTS(SELECT 1 FROM unnest(array_append(g.movs_lado_n,g.mov_lado_1)) x WHERE x IS NULL OR x=ANY(ids) OR NOT EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=x AND v.conciliacion_id=p_id))
 OR (SELECT count(DISTINCT x) FROM unnest(array_append(g.movs_lado_n,g.mov_lado_1)) x)<>cardinality(g.movs_lado_n)+1
 THEN RAISE EXCEPTION 'Invalid or reused grouped movement' USING ERRCODE='22023'; END IF;
 -- The motor defines N_a_1 as company N versus counterparty 1, and 1_a_N as the reverse.
 IF g.tipo IS NULL OR g.tipo NOT IN ('N_a_1','1_a_N') OR
  EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=ANY(g.movs_lado_n) AND v.conciliacion_id=p_id
   AND v.origen IS DISTINCT FROM CASE WHEN g.tipo='N_a_1' THEN 'compania' ELSE 'contraparte' END)
  OR NOT EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=g.mov_lado_1 AND v.conciliacion_id=p_id
   AND v.origen=CASE WHEN g.tipo='N_a_1' THEN 'contraparte' ELSE 'compania' END)
 THEN RAISE EXCEPTION 'Invalid grouped movement origins' USING ERRCODE='22023'; END IF;
 ids:=ids||g.movs_lado_n||g.mov_lado_1;
 INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado,score_confianza,aceptado_por,aceptado_en)
 VALUES(p_id,g.tipo,g.movs_lado_n,g.mov_lado_1,g.total_lado_n_ars,g.total_lado_n_usd,g.importe_lado_1_ars,g.importe_lado_1_usd,g.diferencia_ars,g.diferencia_usd,'aceptado',g.score_confianza,p_actor,now());
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(p_decisiones) LOOP
 d:=jsonb_populate_record(NULL::public.motor_decisiones,item);
 IF (d.mov_compania_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.movimientos WHERE id=d.mov_compania_id AND conciliacion_id=p_id AND origen='compania'))
 OR (d.mov_contraparte_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.movimientos WHERE id=d.mov_contraparte_id AND conciliacion_id=p_id AND origen='contraparte'))
 THEN RAISE EXCEPTION 'Invalid decision movement' USING ERRCODE='22023'; END IF;
 INSERT INTO public.motor_decisiones(conciliacion_id,mov_compania_id,mov_contraparte_id,nivel_match,criterio,score_confianza,clave_compania,clave_contraparte,candidatos_evaluados,candidatos_descartados)
 VALUES(p_id,d.mov_compania_id,d.mov_contraparte_id,d.nivel_match,d.criterio,d.score_confianza,d.clave_compania,d.clave_contraparte,d.candidatos_evaluados,d.candidatos_descartados);
 END LOOP;
 INSERT INTO public.audit_log(usuario_id,grupo_id,accion,entidad,entidad_id,metadata)
 VALUES(p_actor,u.grupo_id,'conciliacion_creada','conciliaciones',p_id,jsonb_build_object('movimientos',jsonb_array_length(p_movimientos),'archivos',jsonb_array_length(p_archivos),'agrupaciones',jsonb_array_length(p_agrupaciones),'decisiones',jsonb_array_length(p_decisiones)));
 RETURN p_id;
END $save$;
REVOKE ALL ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb) TO service_role;


-- Candidate, not deployable until full schema and UI regression.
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


-- Candidate only. No production execution.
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
