-- D008 real historical pilot: exact SELECT-only queries executed 2026-12-23.
-- DOCUMENTATION ONLY; not a migration or CI seed. No raw identities or amounts returned.
-- Run each SELECT separately, with a read-only connection/transaction if available.
-- Inventory excludes valid targets (0); retrospective score is not measurable.
-- The period projection below is diagnostic for this empty snapshot. Before a future
-- nonempty precision pilot, enforce signature availability before the target decision
-- time, 5000-scope cap, grouping/deduplication of test cases, and independent validation.
-- No historic records may be changed merely to qualify them for learning.

SELECT jsonb_build_object(
  'snapshot_utc', now(),
  'conciliaciones', (SELECT coalesce(jsonb_object_agg(estado,n),'{}') FROM (SELECT estado,count(*) n FROM public.conciliaciones GROUP BY estado) s),
  'movimientos', (SELECT coalesce(jsonb_object_agg(coalesce(estado_conciliacion,'NULL'),n),'{}') FROM (SELECT estado_conciliacion,count(*) n FROM public.movimientos GROUP BY estado_conciliacion) s),
  'firmas', (SELECT coalesce(jsonb_object_agg(tipo_firma,n),'{}') FROM (SELECT tipo_firma,count(*) n FROM public.firmas_conciliacion GROUP BY tipo_firma) s),
  'periodos', (SELECT count(*) FROM public.periodos),
  'd002_hash_function', (SELECT pg_get_functiondef(p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='d002_evidence_hash' AND p.pronargs=1),
  'd008_installed', to_regprocedure('public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer)') IS NOT NULL
) AS inventory;

WITH approved AS MATERIALIZED (
 SELECT c.id,c.usuario_id,c.cerrado_por,c.aprobado_por,c.cuenta_proveedor_id,c.contraparte_id,p.grupo_id,p.anio,p.mes,
  (p.anio BETWEEN 1900 AND 9999 AND p.mes BETWEEN 1 AND 12) AS calendar_ok,
  (c.usuario_id IS NOT NULL AND c.cerrado_por IS NOT NULL AND EXISTS (
     SELECT 1 FROM public.firmas_conciliacion f WHERE f.conciliacion_id=c.id AND f.tipo_firma='aprobacion_supervisor'
      AND f.password_verified IS TRUE AND f.usuario_id::text=c.aprobado_por AND f.usuario_id<>c.usuario_id AND f.usuario_id<>c.cerrado_por
  )) AS independent_ok,
  (c.usuario_id IS NOT NULL AND c.cerrado_por IS NOT NULL AND EXISTS (
     SELECT 1 FROM public.firmas_conciliacion f WHERE f.conciliacion_id=c.id AND f.tipo_firma='aprobacion_supervisor'
      AND f.password_verified IS TRUE AND f.usuario_id::text=c.aprobado_por AND f.usuario_id<>c.usuario_id AND f.usuario_id<>c.cerrado_por
      AND f.hash_contenido=public.d002_evidence_hash(c.id)
  )) AS hash_ok,
  EXISTS (SELECT 1 FROM public.cuentas_proveedor a JOIN public.contrapartes cp ON cp.id=a.contraparte_id
       JOIN public.sociedades s ON s.id=a.sociedad_id JOIN public.grupos_trabajo gt ON gt.id=p.grupo_id
       WHERE a.id=c.cuenta_proveedor_id AND cp.id=c.contraparte_id AND cp.grupo_id=p.grupo_id AND s.grupo_id=p.grupo_id
       AND a.activo IS TRUE AND cp.activo IS TRUE AND s.activo IS TRUE AND gt.activo IS TRUE
       AND EXISTS (SELECT 1 FROM public.usuarios u WHERE u.grupo_id=p.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE AND u.rol IN ('operativo','supervisor','admin'))) AS scope_ok
 FROM public.conciliaciones c LEFT JOIN public.periodos p ON p.id=c.periodo_id WHERE c.estado='aprobado'
), eligible AS MATERIALIZED (
 SELECT * FROM approved WHERE calendar_ok AND hash_ok AND scope_ok
), movs AS (
 SELECT e.grupo_id,e.cuenta_proveedor_id,e.contraparte_id,e.anio*12+e.mes as periodo,m.origen,m.tipo_original,m.tipo_normalizado,m.moneda,
  sign(m.importe_ars)::int AS signo_ars,sign(m.importe_usd)::int AS signo_usd,m.estado_conciliacion AS causa
 FROM eligible e JOIN public.movimientos m ON m.conciliacion_id=e.id
 WHERE m.estado_conciliacion IN ('posterior_msu','pendiente_msu','posterior_contraparte','no_contraparte','arrastre','sin_clasificar')
), patterns AS (
 SELECT * FROM movs WHERE origen IN ('compania','contraparte') AND moneda IN ('ARS','USD') AND nullif(btrim(tipo_original),'') IS NOT NULL
 AND nullif(btrim(tipo_normalizado),'') IS NOT NULL AND signo_ars IN (-1,0,1) AND signo_usd IN (-1,0,1) AND (signo_ars<>0 OR signo_usd<>0)
), scope_periods AS (
 SELECT grupo_id, cuenta_proveedor_id, contraparte_id,count(DISTINCT periodo) AS n FROM patterns GROUP BY grupo_id,cuenta_proveedor_id,contraparte_id
), target AS (
 SELECT * FROM patterns WHERE (origen='compania' AND causa IN ('posterior_msu','no_contraparte')) OR (origen='contraparte' AND causa IN ('posterior_contraparte','pendiente_msu'))
), evaluated AS (
 SELECT t.causa AS actual,s.prediction FROM target t CROSS JOIN LATERAL (
 SELECT CASE WHEN count(DISTINCT v.periodo)>=3 AND count(DISTINCT v.causa)=1 AND ((t.origen='compania' AND min(v.causa) IN ('posterior_msu','no_contraparte')) OR (t.origen='contraparte' AND min(v.causa) IN ('posterior_contraparte','pendiente_msu'))) THEN min(v.causa) END AS prediction
 FROM patterns v WHERE v.grupo_id=t.grupo_id AND v.cuenta_proveedor_id=t.cuenta_proveedor_id AND v.contraparte_id=t.contraparte_id
 AND v.periodo BETWEEN t.periodo-12 AND t.periodo-1 AND v.origen=t.origen AND v.tipo_original=t.tipo_original AND v.tipo_normalizado=t.tipo_normalizado
 AND v.moneda=t.moneda AND v.signo_ars=t.signo_ars AND v.signo_usd=t.signo_usd
 ) s
)
SELECT jsonb_build_object(
 'snapshot_utc',now(),
 'approved', (SELECT count(*) FROM approved),
 'independent_signature', (SELECT count(*) FROM approved WHERE independent_ok),
 'valid_hash',(SELECT count(*) FROM approved WHERE hash_ok),
 'eligible_reconciliations',(SELECT count(*) FROM eligible),
 'eligible_scopes',(SELECT count(*) FROM scope_periods),
 'max_distinct_periods_per_scope',coalesce((SELECT max(n) FROM scope_periods),0),
 'eligible_classification_rows_before_pattern',(SELECT count(*) FROM movs),
 'valid_pattern_rows',(SELECT count(*) FROM patterns),
 'target_rows',(SELECT count(*) FROM evaluated),
 'suggestions',(SELECT count(*) FROM evaluated WHERE prediction IS NOT NULL),
 'correct',(SELECT count(*) FROM evaluated WHERE prediction=actual),
 'false_positives',(SELECT count(*) FROM evaluated WHERE prediction IS NOT NULL AND prediction<>actual),
 'abstentions',(SELECT count(*) FROM evaluated WHERE prediction IS NULL)
) AS pilot;

WITH approved AS (SELECT c.*,p.anio,p.mes,p.grupo_id FROM public.conciliaciones c LEFT JOIN public.periodos p ON p.id=c.periodo_id WHERE c.estado='aprobado'),
sig AS (SELECT f.*, c.usuario_id AS preparador,c.cerrado_por,c.aprobado_por,
       public.d002_evidence_hash(c.id) AS vigente FROM approved c JOIN public.firmas_conciliacion f ON f.conciliacion_id=c.id WHERE f.tipo_firma='aprobacion_supervisor')
SELECT jsonb_build_object(
 'approved_evidence',jsonb_build_object(
  'approved_with_period',(SELECT count(*) FROM approved WHERE anio BETWEEN 1900 AND 9999 AND mes BETWEEN 1 AND 12 AND grupo_id IS NOT NULL),
  'approved_with_preparer',(SELECT count(*) FROM approved WHERE usuario_id IS NOT NULL),
  'approved_with_closer',(SELECT count(*) FROM approved WHERE cerrado_por IS NOT NULL),
  'approved_with_approver',(SELECT count(*) FROM approved WHERE aprobado_por IS NOT NULL),
  'supervisor_signatures_on_approved',(SELECT count(*) FROM sig),
  'verified_password',(SELECT count(*) FROM sig WHERE password_verified IS TRUE),
  'signer_matches_approver',(SELECT count(*) FROM sig WHERE usuario_id::text=aprobado_por),
  'signer_distinct_preparer',(SELECT count(*) FROM sig WHERE usuario_id<>preparador),
  'signer_distinct_closer',(SELECT count(*) FROM sig WHERE usuario_id<>cerrado_por),
  'hash_matches_current',(SELECT count(*) FROM sig WHERE hash_contenido=vigente),
  'approved_with_valid_active_scope',(SELECT count(*) FROM approved c WHERE EXISTS(SELECT 1 FROM public.cuentas_proveedor a JOIN public.contrapartes cp ON cp.id=a.contraparte_id JOIN public.sociedades s ON s.id=a.sociedad_id JOIN public.grupos_trabajo gt ON gt.id=c.grupo_id WHERE a.id=c.cuenta_proveedor_id AND cp.id=c.contraparte_id AND cp.grupo_id=c.grupo_id AND s.grupo_id=c.grupo_id AND a.activo IS TRUE AND cp.activo IS TRUE AND s.activo IS TRUE AND gt.activo IS TRUE))
 ),
 'audit_tables',(SELECT jsonb_agg(jsonb_build_object('table',c.relname,'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity,'authenticated_insert',has_table_privilege('authenticated',c.oid,'INSERT'),'authenticated_update',has_table_privilege('authenticated',c.oid,'UPDATE'),'authenticated_delete',has_table_privilege('authenticated',c.oid,'DELETE'))) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname IN ('auditoria','audit_log')),
 'policies',(SELECT jsonb_agg(jsonb_build_object('table',tablename,'policy',policyname,'cmd',cmd,'roles',roles,'qual',qual,'check',with_check) ORDER BY tablename,policyname) FROM pg_policies WHERE schemaname='public' AND tablename IN ('auditoria','audit_log')),
 'd008_present',to_regprocedure('public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer)') IS NOT NULL
) AS controls;

SELECT jsonb_build_object(
 'signature_dates', (SELECT jsonb_build_object('earliest',min(f.firmado_en),'latest',max(f.firmado_en)) FROM public.firmas_conciliacion f JOIN public.conciliaciones c ON c.id=f.conciliacion_id WHERE c.estado='aprobado' AND f.tipo_firma='aprobacion_supervisor'),
 'approved_movements_by_state',(SELECT coalesce(jsonb_object_agg(estado_conciliacion,n),'{}') FROM (SELECT m.estado_conciliacion,count(*) n FROM public.movimientos m JOIN public.conciliaciones c ON c.id=m.conciliacion_id WHERE c.estado='aprobado' GROUP BY m.estado_conciliacion) s),
 'audit_feedback',(SELECT count(*) FROM public.auditoria WHERE accion IN ('aprendizaje_aceptado','aprendizaje_rechazado')),
 'audit_privs', (SELECT jsonb_agg(jsonb_build_object('table',c.relname,'anon_insert',has_table_privilege('anon',c.oid,'INSERT'),'anon_select',has_table_privilege('anon',c.oid,'SELECT'),'authenticated_select',has_table_privilege('authenticated',c.oid,'SELECT'),'service_insert',has_table_privilege('service_role',c.oid,'INSERT'))) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname IN ('audit_log','auditoria'))
) AS history;
