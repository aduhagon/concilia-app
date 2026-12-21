-- D002 candidate: not a production migration. Requires isolated full-schema tests.
BEGIN;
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
COMMIT;
