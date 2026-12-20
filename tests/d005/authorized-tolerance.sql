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
