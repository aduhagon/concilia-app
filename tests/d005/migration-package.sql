-- D005 consolidated candidate; not authorized for production.
BEGIN;
-- SOURCE: tests/d002/migration-package.sql
-- D002 consolidated candidate. NOT authorized for production.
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
-- Recalculate count and amount summaries from persisted records inside the save transaction.
-- Does not rewrite existing records. Classified pending states remain pending.
CREATE FUNCTION public.d005_rebuild_summary(p_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $summary$
 WITH m AS (SELECT * FROM public.movimientos WHERE conciliacion_id=p_id),
 g AS (SELECT * FROM public.matches_agrupados WHERE conciliacion_id=p_id AND estado='aceptado'),
 grouped_ids AS (SELECT unnest(array_append(movs_lado_n,mov_lado_1)) AS id FROM g),
 totals AS (
 SELECT count(*) FILTER(WHERE origen='compania') AS cmp,
 count(*) FILTER(WHERE origen='contraparte') AS cont,
 count(*) FILTER(WHERE estado_conciliacion='conciliado' AND id NOT IN(SELECT id FROM grouped_ids))/2 AS pairs,
 count(*) FILTER(WHERE estado_conciliacion='conciliado_dif_ars')/2 AS fx,
 count(*) FILTER(WHERE estado_conciliacion='conciliado_dif_real')/2 AS dif,
 count(*) FILTER(WHERE estado_conciliacion IN ('conciliado','conciliado_dif_ars','conciliado_dif_real')) AS matched,
 count(*) FILTER(WHERE origen='compania' AND estado_conciliacion IN ('pendiente','posterior_msu','pendiente_msu','posterior_contraparte','no_contraparte','arrastre','sin_clasificar')) AS pc,
 count(*) FILTER(WHERE origen='contraparte' AND estado_conciliacion IN ('pendiente','posterior_msu','pendiente_msu','posterior_contraparte','no_contraparte','arrastre','sin_clasificar')) AS pt,
 count(*) FILTER(WHERE estado_conciliacion='ajuste_propio') AS own,
 coalesce(sum(importe_ars) FILTER(WHERE origen='compania'),0) AS sc,
 coalesce(sum(importe_ars) FILTER(WHERE origen='contraparte'),0) AS st
 FROM m)
 SELECT jsonb_build_object('total_compania',cmp,'total_contraparte',cont,
 'conciliados',pairs+(SELECT count(*) FROM g),'coincidencias_individuales',pairs,
 'grupos_conciliados',(SELECT count(*) FROM g),'movimientos_conciliados',matched,
 'conciliados_dif_ars',fx,'conciliados_dif_real',dif,'pendientes_compania',pc,'pendientes_contraparte',pt,
 'ajustes_propios',own,'saldo_compania_ars',sc,'saldo_contraparte_ars',st,'diferencia_final_ars',sc-st,
 'tipos_no_clasificados_compania',coalesce((SELECT jsonb_agg(DISTINCT tipo_original ORDER BY tipo_original) FROM m WHERE origen='compania' AND estado_conciliacion='tipo_no_clasificado'),'[]'::jsonb),
 'tipos_no_clasificados_contraparte',coalesce((SELECT jsonb_agg(DISTINCT tipo_original ORDER BY tipo_original) FROM m WHERE origen='contraparte' AND estado_conciliacion='tipo_no_clasificado'),'[]'::jsonb))
 FROM totals
$summary$;
REVOKE ALL ON FUNCTION public.d005_rebuild_summary(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_rebuild_summary(uuid) TO service_role;

-- Final save invariant: every matched movement belongs to exactly one supported bilateral match.
CREATE FUNCTION public.d005_verify_match_coverage(p_id uuid) RETURNS void
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $coverage$
BEGIN
 IF EXISTS (
 SELECT 1 FROM public.motor_decisiones d
 LEFT JOIN public.movimientos a ON a.id=d.mov_compania_id AND a.conciliacion_id=p_id
 LEFT JOIN public.movimientos b ON b.id=d.mov_contraparte_id AND b.conciliacion_id=p_id
 WHERE d.conciliacion_id=p_id AND
 (a.id IS NULL OR b.id IS NULL OR a.origen IS DISTINCT FROM 'compania' OR b.origen IS DISTINCT FROM 'contraparte'
 OR a.estado_conciliacion IS DISTINCT FROM b.estado_conciliacion
 OR a.estado_conciliacion IS NULL OR a.estado_conciliacion NOT IN ('conciliado','conciliado_dif_ars','conciliado_dif_real')
 OR a.importe_ars IS NULL OR a.importe_usd IS NULL OR b.importe_ars IS NULL OR b.importe_usd IS NULL
 OR a.importe_ars::text IN ('NaN','Infinity','-Infinity') OR a.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR b.importe_ars::text IN ('NaN','Infinity','-Infinity') OR b.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR (a.moneda IS NOT NULL AND b.moneda IS NOT NULL AND a.moneda<>b.moneda)
 OR (coalesce(a.moneda='USD',false) OR a.importe_usd<>0) IS DISTINCT FROM (coalesce(b.moneda='USD',false) OR b.importe_usd<>0)
 OR (a.moneda='USD' AND a.importe_usd=0) OR (b.moneda='USD' AND b.importe_usd=0)
 OR (a.importe_ars<>0 AND b.importe_ars<>0 AND sign(a.importe_ars)<>sign(b.importe_ars))
 OR (a.importe_usd<>0 AND b.importe_usd<>0 AND sign(a.importe_usd)<>sign(b.importe_usd))
 OR (a.estado_conciliacion IN ('conciliado','conciliado_dif_ars') AND abs(a.importe_usd-b.importe_usd)>0.01))
 ) THEN RAISE EXCEPTION 'Invalid individual match evidence' USING ERRCODE='22023'; END IF;
 IF EXISTS (
 WITH used AS (
 SELECT mov_compania_id AS id FROM public.motor_decisiones WHERE conciliacion_id=p_id
 UNION ALL SELECT mov_contraparte_id FROM public.motor_decisiones WHERE conciliacion_id=p_id
 UNION ALL SELECT unnest(array_append(movs_lado_n,mov_lado_1)) FROM public.matches_agrupados WHERE conciliacion_id=p_id AND estado='aceptado'
 ), counts AS (SELECT id,count(*) AS n FROM used GROUP BY id)
 SELECT 1 FROM public.movimientos m LEFT JOIN counts c ON c.id=m.id
 WHERE m.conciliacion_id=p_id AND coalesce(c.n,0) IS DISTINCT FROM
 CASE WHEN m.estado_conciliacion IN ('conciliado','conciliado_dif_ars','conciliado_dif_real') THEN 1::bigint ELSE 0::bigint END
 ) THEN RAISE EXCEPTION 'Missing or duplicate match evidence' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.matches_agrupados WHERE conciliacion_id=p_id AND estado='aceptado' AND abs(diferencia_usd)>0.01)
 THEN RAISE EXCEPTION 'Grouped USD tolerance exceeded' USING ERRCODE='22023'; END IF;
END $coverage$;
REVOKE ALL ON FUNCTION public.d005_verify_match_coverage(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_verify_match_coverage(uuid) TO service_role;

-- Verify exact/grouped matches against the current authorized counterparty template.
-- Locks the template through commit. Rule selection mirrors client prefix matching/priority.
CREATE FUNCTION public.d005_rule_for_movement(rules jsonb, origin text, original text) RETURNS jsonb
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='' AS $rule$
 SELECT rule FROM jsonb_array_elements(rules) WITH ORDINALITY AS r(rule,ord)
 WHERE EXISTS(SELECT 1 FROM jsonb_array_elements_text(CASE WHEN origin='compania' THEN rule->'tipo_compania' ELSE rule->'tipo_contraparte' END) t(value)
 WHERE starts_with(upper(btrim(original)),upper(t.value)))
 ORDER BY coalesce((rule->>'prioridad')::numeric,100),ord LIMIT 1
$rule$;
CREATE FUNCTION public.d005_rule_tolerance(rule jsonb, config jsonb) RETURNS numeric
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $tol$
DECLARE v jsonb; n numeric;
BEGIN
 IF rule IS NULL OR nullif(rule->>'id','') IS NULL THEN RAISE EXCEPTION 'Missing authorized rule' USING ERRCODE='22023'; END IF;
 v:=coalesce(nullif(rule->'tolerancia_importe_override','null'::jsonb),config->'tolerancia_importe');
 IF jsonb_typeof(v) IS DISTINCT FROM 'number' THEN RAISE EXCEPTION 'Invalid authorized tolerance' USING ERRCODE='22023'; END IF;
 n:=(v#>>'{}')::numeric;
 IF n<0 THEN RAISE EXCEPTION 'Negative authorized tolerance' USING ERRCODE='22023'; END IF;
 RETURN n;
END $tol$;
CREATE FUNCTION public.d005_verify_authorized_tolerance(p_id uuid,p_cp uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $verify$
DECLARE t record; a record; b record; g record; r jsonb; other jsonb; tol numeric;
BEGIN
 SELECT id,config,reglas_tipos INTO STRICT t FROM public.plantillas_proveedor WHERE contraparte_id=p_cp FOR SHARE;
 IF jsonb_typeof(t.reglas_tipos) IS DISTINCT FROM 'array' OR jsonb_typeof(t.config) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Invalid authorized template' USING ERRCODE='22023'; END IF;
 FOR a IN SELECT m.*,d.mov_contraparte_id FROM public.movimientos m JOIN public.motor_decisiones d ON d.mov_compania_id=m.id WHERE d.conciliacion_id=p_id AND m.estado_conciliacion='conciliado' LOOP
 SELECT * INTO STRICT b FROM public.movimientos WHERE id=a.mov_contraparte_id AND conciliacion_id=p_id;
 r:=public.d005_rule_for_movement(t.reglas_tipos,a.origen,a.tipo_original);
 other:=public.d005_rule_for_movement(t.reglas_tipos,b.origen,b.tipo_original);
 tol:=public.d005_rule_tolerance(r,t.config);
 IF other IS NULL OR r->>'id' IS DISTINCT FROM other->>'id' OR a.tipo_normalizado IS DISTINCT FROM r->>'id' OR b.tipo_normalizado IS DISTINCT FROM r->>'id' OR abs(a.importe_ars-b.importe_ars)>tol THEN RAISE EXCEPTION 'Individual match exceeds authorized rule or tolerance' USING ERRCODE='22023'; END IF;
 END LOOP;
 FOR g IN SELECT * FROM public.matches_agrupados WHERE conciliacion_id=p_id AND estado='aceptado' LOOP
 SELECT * INTO STRICT b FROM public.movimientos WHERE id=g.mov_lado_1 AND conciliacion_id=p_id;
 r:=public.d005_rule_for_movement(t.reglas_tipos,b.origen,b.tipo_original);
 tol:=public.d005_rule_tolerance(r,t.config);
 IF r->>'metodo_match' IS DISTINCT FROM 'importe_fecha' OR b.tipo_normalizado IS DISTINCT FROM r->>'id' OR abs(g.diferencia_ars)>tol THEN RAISE EXCEPTION 'Group exceeds authorized rule or tolerance' USING ERRCODE='22023'; END IF;
 FOR a IN SELECT * FROM public.movimientos WHERE conciliacion_id=p_id AND id=ANY(g.movs_lado_n) LOOP
 other:=public.d005_rule_for_movement(t.reglas_tipos,a.origen,a.tipo_original);
 IF other IS NULL OR other->>'id' IS DISTINCT FROM r->>'id' OR a.tipo_normalizado IS DISTINCT FROM r->>'id' THEN RAISE EXCEPTION 'Grouped movement uses wrong authorized rule' USING ERRCODE='22023'; END IF;
 END LOOP;
 END LOOP;
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'Missing or ambiguous authorized template' USING ERRCODE='22023';
END $verify$;
REVOKE ALL ON FUNCTION public.d005_rule_for_movement(jsonb,text,text),public.d005_rule_tolerance(jsonb,jsonb),public.d005_verify_authorized_tolerance(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_rule_for_movement(jsonb,text,text),public.d005_rule_tolerance(jsonb,jsonb),public.d005_verify_authorized_tolerance(uuid,uuid) TO service_role;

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
 PERFORM public.d005_verify_match_coverage(p_id);
 PERFORM public.d005_verify_authorized_tolerance(p_id,cp);
 UPDATE public.conciliaciones SET resumen=public.d005_rebuild_summary(p_id) WHERE id=p_id;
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


-- SOURCE: tests/d005/notification-hardening.sql
-- D005 candidate only; apply after D002. Do not run on production without explicit authorization.
-- Old browser-callable notification endpoints must not accept forged actors or recipients.
REVOKE EXECUTE ON FUNCTION public.crear_notificaciones_cierre(uuid,uuid,text,text,text) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.crear_notificacion_aprobacion(uuid,uuid,text,text,text,uuid) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.crear_notificacion_reapertura(uuid,uuid,text,text,text,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE ON public.notificaciones FROM PUBLIC,anon,authenticated;
GRANT UPDATE(leida) ON public.notificaciones TO authenticated;
-- The existing per-user SELECT and UPDATE RLS policies remain required.
CREATE FUNCTION public.d005_notificar_transicion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE r record; actor record; titulo text; tipo text;
BEGIN
 IF NEW.accion NOT IN ('cerrado_operativo','aprobado','reabierto') THEN RETURN NEW; END IF;
 SELECT c.id,c.estado,c.usuario_id,c.cerrado_por,c.aprobado_por,c.reabierto_por,c.periodo_label,p.grupo_id,p.nombre
 INTO r FROM public.conciliaciones c JOIN public.contrapartes p ON p.id=c.contraparte_id WHERE c.id=NEW.conciliacion_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing reconciliation' USING ERRCODE='42501'; END IF;
 SELECT u.id,u.nombre,u.grupo_id,u.rol INTO actor FROM public.usuarios u WHERE u.id=NEW.usuario_id AND u.activo IS TRUE AND u.primer_login IS FALSE;
 IF NOT FOUND OR actor.grupo_id IS DISTINCT FROM r.grupo_id OR r.estado IS DISTINCT FROM NEW.estado_nuevo OR NEW.accion IS DISTINCT FROM NEW.estado_nuevo THEN
  RAISE EXCEPTION 'Notification scope denied' USING ERRCODE='42501';
 END IF;
 IF NEW.accion='cerrado_operativo' THEN
  IF r.cerrado_por IS DISTINCT FROM actor.id OR NEW.estado_anterior NOT IN ('finalizada','reabierto') THEN RAISE EXCEPTION 'Invalid closure evidence' USING ERRCODE='42501'; END IF;
  INSERT INTO public.notificaciones(usuario_id,tipo,titulo,mensaje,conciliacion_id,origen_id)
  SELECT u.id,'conciliacion_cerrada','Conciliación lista para aprobar',actor.nombre||' cerró la conciliación de '||r.nombre||' · '||coalesce(r.periodo_label,'sin período'),r.id,actor.id
  FROM public.usuarios u WHERE u.grupo_id=r.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE AND u.rol IN ('admin','supervisor') AND u.id<>actor.id AND u.id IS DISTINCT FROM r.usuario_id;
 ELSE
  IF actor.rol NOT IN ('admin','supervisor') OR (NEW.accion='aprobado' AND (r.aprobado_por IS DISTINCT FROM actor.id::text OR NEW.estado_anterior<>'cerrado_operativo')) OR (NEW.accion='reabierto' AND (r.reabierto_por IS DISTINCT FROM actor.id OR NEW.estado_anterior NOT IN ('aprobado','cerrado_operativo'))) THEN RAISE EXCEPTION 'Invalid supervisor evidence' USING ERRCODE='42501'; END IF;
  tipo:=CASE WHEN NEW.accion='aprobado' THEN 'conciliacion_aprobada' ELSE 'conciliacion_reabierta' END;
  titulo:=CASE WHEN NEW.accion='aprobado' THEN 'Conciliación aprobada' ELSE 'Conciliación reabierta' END;
  INSERT INTO public.notificaciones(usuario_id,tipo,titulo,mensaje,conciliacion_id,origen_id)
  SELECT u.id,tipo,titulo,actor.nombre||' · '||titulo||' · '||r.nombre||' · '||coalesce(r.periodo_label,'sin período'),r.id,actor.id
  FROM public.usuarios u WHERE u.id=r.usuario_id AND u.grupo_id=r.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.d005_notificar_transicion() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_notificar_transicion() TO service_role;
CREATE TRIGGER d005_notificar_transicion AFTER INSERT ON public.conciliacion_historial FOR EACH ROW EXECUTE FUNCTION public.d005_notificar_transicion();

-- SOURCE: tests/d005/invitation-hardening.sql
-- Candidate only. Admin onboarding must remain a separate trusted path.
CREATE FUNCTION public.d005_puede_invitar(p_grupo uuid,p_rol text,p_creador uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.usuarios u WHERE u.id=p_creador AND u.id=auth.uid()
 AND u.grupo_id=p_grupo AND u.activo IS TRUE AND u.primer_login IS FALSE
 AND ((u.rol='supervisor' AND p_rol='operativo') OR (u.rol='admin' AND p_rol IN ('operativo','supervisor'))))
$$;
REVOKE ALL ON FUNCTION public.d005_puede_invitar(uuid,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.d005_puede_invitar(uuid,text,uuid) TO authenticated;
DROP POLICY invitaciones_insert ON public.invitaciones;
CREATE POLICY invitaciones_insert ON public.invitaciones FOR INSERT TO authenticated
WITH CHECK(public.d005_puede_invitar(grupo_id,rol,creado_por) AND usado IS FALSE AND expira_at>now() AND expira_at<=now()+interval '49 hours' AND token ~ '^[0-9a-f]{64}$');
DROP POLICY invitaciones_update ON public.invitaciones;
CREATE POLICY invitaciones_update ON public.invitaciones FOR UPDATE TO authenticated
USING(public.d005_puede_invitar(grupo_id,rol,auth.uid()) AND usado IS FALSE)
WITH CHECK(public.d005_puede_invitar(grupo_id,rol,auth.uid()) AND usado IS TRUE);
REVOKE UPDATE,DELETE,TRUNCATE ON public.invitaciones FROM PUBLIC,anon,authenticated;
GRANT UPDATE(usado) ON public.invitaciones TO authenticated;
CREATE FUNCTION public.d005_validar_claim_invitacion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF OLD.usado IS FALSE AND NEW.usado IS TRUE AND current_user='service_role' THEN
  IF NOT EXISTS(SELECT 1 FROM public.usuarios u WHERE u.id=OLD.creado_por AND u.grupo_id=OLD.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE AND ((u.rol='supervisor' AND OLD.rol='operativo') OR (u.rol='admin' AND OLD.rol IN ('operativo','supervisor')))) THEN
   RAISE EXCEPTION 'Invitation issuer no longer authorized' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER d005_validar_claim_invitacion BEFORE UPDATE OF usado ON public.invitaciones FOR EACH ROW EXECUTE FUNCTION public.d005_validar_claim_invitacion();

-- SOURCE: tests/d005/admin-hardening.sql
-- D005 candidate, after D002; never apply directly to production.
CREATE OR REPLACE FUNCTION public.set_usuario_activo(p_usuario_id uuid,p_activo boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE g uuid; target public.usuarios%ROWTYPE;
BEGIN
 IF public.es_super_admin() IS DISTINCT FROM true OR p_activo IS NULL THEN RAISE EXCEPTION 'Unauthorized' USING ERRCODE='42501'; END IF;
 SELECT grupo_id INTO g FROM public.usuarios WHERE id=p_usuario_id;
 IF g IS NULL THEN RAISE EXCEPTION 'Unknown user' USING ERRCODE='42501'; END IF;
 -- Serialize administrative decisions for this organization before locking users.
 PERFORM 1 FROM public.grupos_trabajo WHERE id=g FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown group' USING ERRCODE='42501'; END IF;
 SELECT * INTO target FROM public.usuarios WHERE id=p_usuario_id AND grupo_id=g FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'User changed group' USING ERRCODE='42501'; END IF;
 IF NOT p_activo AND target.rol='admin' AND target.activo IS TRUE AND NOT EXISTS(
 SELECT 1 FROM public.usuarios WHERE grupo_id=g AND rol='admin' AND activo IS TRUE AND id<>p_usuario_id
 ) THEN RAISE EXCEPTION 'Cannot disable last active administrator' USING ERRCODE='42501'; END IF;
 UPDATE public.usuarios SET activo=p_activo,updated_at=now() WHERE id=p_usuario_id AND grupo_id=g;
END $$;
REVOKE ALL ON FUNCTION public.set_usuario_activo(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_usuario_activo(uuid,boolean) TO authenticated;

-- SOURCE: tests/d005/group-hardening.sql
-- D005 candidate: preserve individually disabled users across group suspension.
-- Apply only after D002 and D005 admin hardening. Not production-ready.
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

-- SOURCE: tests/d005/group-admin-hardening.sql
-- D005 candidate, after D002; never apply directly to production.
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

-- SOURCE: tests/d005/group-write-guard.sql
-- Candidate after group-hardening. Not for production.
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

-- SOURCE: tests/d005/group-session-guard.sql
-- D005 candidate after group write guard. Not for production.
-- Existing sessions cannot use group-scoped RLS helpers after suspension.
CREATE OR REPLACE FUNCTION public.get_mi_grupo_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT u.grupo_id FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id
 WHERE u.id=auth.uid() AND u.activo IS TRUE AND g.activo IS TRUE
$fn$;
CREATE OR REPLACE FUNCTION public.get_mi_rol() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT u.rol FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id
 WHERE u.id=auth.uid() AND u.activo IS TRUE AND g.activo IS TRUE
$fn$;
REVOKE ALL ON FUNCTION public.get_mi_grupo_id(),public.get_mi_rol() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_mi_grupo_id(),public.get_mi_rol() TO authenticated;
-- Protect the group flag from direct client mutation; trusted administrative RPC
-- remains SECURITY DEFINER. No change to other group columns.
CREATE FUNCTION public.d005_guard_group_flag() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $fn$
BEGIN
 IF current_user IN ('anon','authenticated','service_role') AND NEW.activo IS DISTINCT FROM OLD.activo THEN
  RAISE EXCEPTION 'Group status requires administrative RPC' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $fn$;
CREATE TRIGGER d005_guard_group_flag BEFORE UPDATE OF activo ON public.grupos_trabajo FOR EACH ROW EXECUTE FUNCTION public.d005_guard_group_flag();

-- SOURCE: tests/d005/period-hardening.sql
-- D005 candidate after D002/D005 security migrations. Do not apply to production.
CREATE OR REPLACE FUNCTION public.cerrar_periodo(p_periodo_id uuid,p_observacion text DEFAULT NULL::text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $close$
DECLARE p public.periodos%ROWTYPE; total bigint; aprobadas bigint;
BEGIN
 IF public.get_mi_rol() IS NULL OR public.get_mi_rol() NOT IN ('admin','supervisor') THEN
 RETURN jsonb_build_object('ok',false,'error','Sin permisos para cerrar períodos'); END IF;
 SELECT * INTO p FROM public.periodos WHERE id=p_periodo_id AND grupo_id=public.get_mi_grupo_id() FOR UPDATE;
 IF NOT FOUND OR p.estado IS DISTINCT FROM 'abierto' THEN RETURN jsonb_build_object('ok',false,'error','Período no disponible'); END IF;
 SELECT count(*),count(*) FILTER(WHERE estado='aprobado') INTO total,aprobadas FROM public.conciliaciones WHERE periodo_id=p.id;
 IF total=0 OR aprobadas<>total THEN RETURN jsonb_build_object('ok',false,'error','Se requieren conciliaciones y todas deben estar aprobadas','total',total,'aprobadas',aprobadas); END IF;
 UPDATE public.periodos SET estado='cerrado',updated_at=now() WHERE id=p.id;
 INSERT INTO public.audit_log(grupo_id,usuario_id,accion,entidad,entidad_id,metadata)
 VALUES(p.grupo_id,auth.uid(),'periodo_cerrado','periodos',p.id,jsonb_build_object('observacion',coalesce(p_observacion,'Cierre de período: '||p.label),'total',total,'aprobadas',aprobadas));
 RETURN jsonb_build_object('ok',true,'label',p.label,'total',total,'aprobadas',aprobadas,'pct_aprobado',100);
END $close$;
REVOKE ALL ON FUNCTION public.cerrar_periodo(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.cerrar_periodo(uuid,text) TO authenticated;
-- Lock the same period row on any insert or state transition, including reopening.
CREATE FUNCTION public.d005_guard_periodo_conciliacion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
DECLARE status text;
BEGIN
 IF TG_OP='UPDATE' AND NEW.periodo_id IS DISTINCT FROM OLD.periodo_id THEN RAISE EXCEPTION 'Period immutable' USING ERRCODE='42501'; END IF;
 IF NEW.periodo_id IS NULL THEN RAISE EXCEPTION 'Period required' USING ERRCODE='42501'; END IF;
 SELECT estado INTO status FROM public.periodos WHERE id=NEW.periodo_id FOR SHARE;
 IF status IS DISTINCT FROM 'abierto' THEN RAISE EXCEPTION 'Period closed or unavailable' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_periodo_conciliacion BEFORE INSERT OR UPDATE OF estado,periodo_id ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.d005_guard_periodo_conciliacion();
CREATE FUNCTION public.d005_guard_periodo_estado() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF current_user IN ('anon','authenticated','service_role') AND NEW.estado IS DISTINCT FROM OLD.estado THEN RAISE EXCEPTION 'Period status requires trusted RPC' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_periodo_estado BEFORE UPDATE OF estado ON public.periodos FOR EACH ROW EXECUTE FUNCTION public.d005_guard_periodo_estado();


-- SOURCE: tests/d005/notification-session-guard.sql
-- Candidate after consolidated D005 package.
CREATE POLICY d005_notification_active_session ON public.notificaciones AS RESTRICTIVE FOR ALL TO authenticated
USING (public.get_mi_grupo_id() IS NOT NULL AND usuario_id=auth.uid())
WITH CHECK (public.get_mi_grupo_id() IS NOT NULL AND usuario_id=auth.uid());


-- SOURCE: tests/d005/period-identity-guard.sql
-- D005 candidate. Preserve period identity and prevent creation in closed state.
CREATE FUNCTION public.d005_guard_period_identity() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.estado IS DISTINCT FROM 'abierto' THEN RAISE EXCEPTION 'New period must be open' USING ERRCODE='42501'; END IF;
  RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN
  IF OLD.estado IS DISTINCT FROM 'abierto' OR EXISTS(SELECT 1 FROM public.conciliaciones WHERE periodo_id=OLD.id) THEN RAISE EXCEPTION 'Period has accounting evidence' USING ERRCODE='42501'; END IF;
  RETURN OLD;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.grupo_id IS DISTINCT FROM OLD.grupo_id OR NEW.anio IS DISTINCT FROM OLD.anio OR NEW.mes IS DISTINCT FROM OLD.mes OR NEW.fecha_inicio IS DISTINCT FROM OLD.fecha_inicio OR NEW.fecha_fin IS DISTINCT FROM OLD.fecha_fin OR NEW.label IS DISTINCT FROM OLD.label THEN
  RAISE EXCEPTION 'Period identity immutable' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_period_identity BEFORE INSERT OR UPDATE OR DELETE ON public.periodos FOR EACH ROW EXECUTE FUNCTION public.d005_guard_period_identity();
REVOKE DELETE,TRUNCATE ON public.periodos FROM PUBLIC,anon,authenticated;


-- SOURCE: tests/d005/group-amount-guard.sql
-- Candidate: validate persisted group amounts and prevent cross-use with individual decisions.
CREATE FUNCTION public.d005_verify_group_amounts() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
DECLARE n bigint; a numeric; u numeric; a1 numeric; u1 numeric;
BEGIN
 IF NEW.estado IS DISTINCT FROM 'aceptado' THEN RETURN NEW; END IF;
 IF coalesce(cardinality(NEW.movs_lado_n),0)<2 OR cardinality(NEW.movs_lado_n)>5 THEN RAISE EXCEPTION 'Invalid group size' USING ERRCODE='22023'; END IF;
 SELECT count(*),sum(abs(importe_ars)),sum(abs(importe_usd)) INTO n,a,u FROM public.movimientos WHERE conciliacion_id=NEW.conciliacion_id AND id=ANY(NEW.movs_lado_n) AND estado_conciliacion='conciliado';
 SELECT abs(importe_ars),abs(importe_usd) INTO a1,u1 FROM public.movimientos WHERE conciliacion_id=NEW.conciliacion_id AND id=NEW.mov_lado_1 AND estado_conciliacion='conciliado';
 IF n<>cardinality(NEW.movs_lado_n) OR a IS NULL OR u IS NULL OR a1 IS NULL OR u1 IS NULL
 OR NEW.total_lado_n_ars IS NULL OR NEW.total_lado_n_usd IS NULL OR NEW.importe_lado_1_ars IS NULL OR NEW.importe_lado_1_usd IS NULL OR NEW.diferencia_ars IS NULL OR NEW.diferencia_usd IS NULL
 OR abs(NEW.total_lado_n_ars-a)>0.0001 OR abs(NEW.total_lado_n_usd-u)>0.0001 OR abs(NEW.importe_lado_1_ars-a1)>0.0001 OR abs(NEW.importe_lado_1_usd-u1)>0.0001 OR abs(NEW.diferencia_ars-(a-a1))>0.0001 OR abs(NEW.diferencia_usd-(u-u1))>0.0001 THEN
 RAISE EXCEPTION 'Grouped amounts disagree with persisted movements' USING ERRCODE='22023'; END IF;
 IF EXISTS (
 SELECT 1 FROM public.movimientos m CROSS JOIN public.movimientos o
 WHERE m.conciliacion_id=NEW.conciliacion_id AND o.conciliacion_id=NEW.conciliacion_id
 AND m.id=ANY(NEW.movs_lado_n) AND o.id=NEW.mov_lado_1
 AND (m.importe_ars IS NULL OR m.importe_usd IS NULL OR o.importe_ars IS NULL OR o.importe_usd IS NULL
 OR m.importe_ars::text IN ('NaN','Infinity','-Infinity') OR m.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR o.importe_ars::text IN ('NaN','Infinity','-Infinity') OR o.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR (m.moneda IS NOT NULL AND o.moneda IS NOT NULL AND m.moneda<>o.moneda)
 OR (coalesce(m.moneda='USD',false) OR m.importe_usd<>0) IS DISTINCT FROM (coalesce(o.moneda='USD',false) OR o.importe_usd<>0)
 OR (m.moneda='USD' AND m.importe_usd=0) OR (o.moneda='USD' AND o.importe_usd=0)
 OR (m.importe_ars<>0 AND o.importe_ars<>0 AND sign(m.importe_ars)<>sign(o.importe_ars))
 OR (m.importe_usd<>0 AND o.importe_usd<>0 AND sign(m.importe_usd)<>sign(o.importe_usd)))
 ) THEN RAISE EXCEPTION 'Incompatible group currencies or signs' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.motor_decisiones d WHERE d.conciliacion_id=NEW.conciliacion_id AND (d.mov_compania_id=ANY(array_append(NEW.movs_lado_n,NEW.mov_lado_1)) OR d.mov_contraparte_id=ANY(array_append(NEW.movs_lado_n,NEW.mov_lado_1)))) THEN RAISE EXCEPTION 'Grouped movement already used in individual decision' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_verify_group_amounts BEFORE INSERT OR UPDATE ON public.matches_agrupados FOR EACH ROW EXECUTE FUNCTION public.d005_verify_group_amounts();
CREATE FUNCTION public.d005_verify_decision_group_overlap() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF EXISTS(SELECT 1 FROM public.matches_agrupados g WHERE g.conciliacion_id=NEW.conciliacion_id AND g.estado='aceptado' AND (NEW.mov_compania_id=ANY(array_append(g.movs_lado_n,g.mov_lado_1)) OR NEW.mov_contraparte_id=ANY(array_append(g.movs_lado_n,g.mov_lado_1)))) THEN RAISE EXCEPTION 'Individual decision reuses grouped movement' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_verify_decision_group_overlap BEFORE INSERT OR UPDATE ON public.motor_decisiones FOR EACH ROW EXECUTE FUNCTION public.d005_verify_decision_group_overlap();

-- D005 assets: existing public branding reads remain (login needs them).
-- Upload/overwrite only by active administrators in their own group folder.
DROP POLICY allow_upload_assets ON storage.objects;
DROP POLICY allow_update_assets ON storage.objects;
CREATE POLICY allow_upload_assets ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id='assets' AND (SELECT public.get_mi_rol())='admin' AND split_part(name,'/',1)=(SELECT public.get_mi_grupo_id())::text AND position('/' in name)>0);
CREATE POLICY allow_update_assets ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id='assets' AND (SELECT public.get_mi_rol())='admin' AND split_part(name,'/',1)=(SELECT public.get_mi_grupo_id())::text AND position('/' in name)>0)
WITH CHECK (bucket_id='assets' AND (SELECT public.get_mi_rol())='admin' AND split_part(name,'/',1)=(SELECT public.get_mi_grupo_id())::text AND position('/' in name)>0);

COMMIT;
