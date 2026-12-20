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
