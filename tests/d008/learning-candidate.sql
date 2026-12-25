-- D008 candidate only; no production execution authorized.
BEGIN;
CREATE FUNCTION public.d008_votos_clasificacion(p_actor uuid,p_cuenta uuid,p_contraparte uuid,p_anio integer,p_mes integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' AS $fn$
DECLARE g uuid; result jsonb;
BEGIN
 IF p_anio IS NULL OR p_anio NOT BETWEEN 1900 AND 9999 OR p_mes IS NULL OR p_mes NOT BETWEEN 1 AND 12 THEN
  RAISE EXCEPTION 'Invalid period' USING ERRCODE='22023';
 END IF;
 SELECT u.grupo_id INTO g FROM public.usuarios u JOIN public.grupos_trabajo gt ON gt.id=u.grupo_id
 WHERE u.id=p_actor AND u.activo IS TRUE AND u.primer_login IS FALSE AND gt.activo IS TRUE
 AND u.rol IN ('operativo','supervisor','admin');
 IF g IS NULL OR NOT EXISTS(SELECT 1 FROM public.cuentas_proveedor a JOIN public.contrapartes cp ON cp.id=a.contraparte_id
 JOIN public.sociedades s ON s.id=a.sociedad_id WHERE a.id=p_cuenta AND cp.id=p_contraparte
 AND cp.grupo_id=g AND s.grupo_id=g AND a.activo IS TRUE AND cp.activo IS TRUE AND s.activo IS TRUE) THEN
  RAISE EXCEPTION 'Scope denied' USING ERRCODE='42501';
 END IF;
 WITH valid AS MATERIALIZED (
  SELECT c.id, p.anio*12+p.mes AS periodo FROM public.conciliaciones c JOIN public.periodos p ON p.id=c.periodo_id
  WHERE c.estado='aprobado' AND c.cuenta_proveedor_id=p_cuenta AND c.contraparte_id=p_contraparte AND p.grupo_id=g
   AND p.anio*12+p.mes BETWEEN p_anio*12+p_mes-12 AND p_anio*12+p_mes-1
   AND c.usuario_id IS NOT NULL AND c.cerrado_por IS NOT NULL
   AND EXISTS(SELECT 1 FROM public.firmas_conciliacion f WHERE f.conciliacion_id=c.id
    AND f.tipo_firma='aprobacion_supervisor' AND f.password_verified IS TRUE
    AND f.usuario_id::text=c.aprobado_por AND f.usuario_id<>c.usuario_id AND f.usuario_id<>c.cerrado_por
    AND f.hash_contenido=public.d002_evidence_hash(c.id))
 ), votes AS (
  -- Preserve the legacy labels as abstention evidence. Both the TS engine and
  -- feedback RPC reject incompatible or mixed causes; never remap old votes.
  SELECT DISTINCT v.periodo,m.origen,m.tipo_original,m.tipo_normalizado,m.moneda,
    sign(m.importe_ars)::int signo_ars,sign(m.importe_usd)::int signo_usd,m.estado_conciliacion causa
  FROM valid v JOIN public.movimientos m ON m.conciliacion_id=v.id
  WHERE m.estado_conciliacion IN ('posterior_msu','pendiente_msu','posterior_contraparte','no_contraparte','arrastre','sin_clasificar')
    AND m.moneda IN ('ARS','USD') AND m.tipo_original IS NOT NULL AND m.tipo_normalizado IS NOT NULL
    AND m.importe_ars IS NOT NULL AND m.importe_usd IS NOT NULL
 )
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.periodo,x.origen,x.tipo_original,x.tipo_normalizado,x.moneda,x.signo_ars,x.signo_usd,x.causa),'[]'::jsonb) INTO result
 FROM (SELECT * FROM votes LIMIT 5001) x;
 IF jsonb_array_length(result)>5000 THEN RAISE EXCEPTION 'Learning scope exceeds safe limit' USING ERRCODE='54000'; END IF;
 RETURN result;
END $fn$;
REVOKE ALL ON FUNCTION public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer) TO service_role;
COMMIT;
