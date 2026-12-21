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
