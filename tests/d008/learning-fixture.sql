\set ON_ERROR_STOP on
\ir ../d002/browser-seed.sql
ALTER TABLE public.grupos_trabajo ADD COLUMN activo boolean NOT NULL DEFAULT true;
\ir learning-candidate.sql
\ir feedback-candidate.sql
INSERT INTO public.periodos (id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado)
SELECT ('61000000-0000-0000-0000-00000000000'||n)::uuid,'20000000-0000-0000-0000-000000000001','D008 synthetic '||n,2026,n,make_date(2026,n,1), (make_date(2026,n,1)+interval '1 month - 1 day')::date,'abierto' FROM generate_series(1,5)n;
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado)
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',('61000000-0000-0000-0000-00000000000'||n)::uuid,'finalizada' FROM generate_series(1,5)n;
-- Historical incompatible pairings existed before the new write guard.
INSERT INTO public.movimientos(id,conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
VALUES('92000000-0000-0000-0000-000000000001','71000000-0000-0000-0000-000000000001','contraparte','BLOCK','factura','ARS',111,0,'posterior_contraparte'),
      ('92000000-0000-0000-0000-000000000002','71000000-0000-0000-0000-000000000002','compania','LEG','factura','ARS',222,0,'posterior_msu');
\ir posterioridad-candidate.sql
DO $$ BEGIN
 FOR i IN 1..4 LOOP
  BEGIN
   INSERT INTO public.movimientos(conciliacion_id,origen,estado_conciliacion,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd)
   VALUES('71000000-0000-0000-0000-000000000004',CASE WHEN i IN (1,3) THEN 'compania' ELSE 'contraparte' END,CASE i WHEN 1 THEN 'posterior_msu' WHEN 2 THEN 'posterior_contraparte' WHEN 3 THEN 'pendiente_msu' ELSE 'no_contraparte' END,'FAC','factura','ARS',100,0);
   RAISE EXCEPTION 'Legacy pairing accepted on new write';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
END $$;
INSERT INTO public.movimientos(conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'compania','FAC','factura','ARS',100,0,'posterior_contraparte' FROM generate_series(1,5)n;
-- Duplicate evidence in one period does not count as a second vote.
INSERT INTO public.movimientos(conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
VALUES('71000000-0000-0000-0000-000000000001','compania','FAC','factura','ARS',200,0,'posterior_contraparte');
-- Both corrected origin/cause pairs and a conflicted pattern.
INSERT INTO public.movimientos(conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'contraparte','EXT','factura','ARS',100,0,'posterior_msu' FROM generate_series(1,3)n
UNION ALL
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'contraparte','BLOCK','factura','ARS',100,0,'pendiente_msu' FROM generate_series(1,3)n;
SET ROLE service_role;
DO $test$
DECLARE n integer; p uuid; votes jsonb; patron jsonb:='{"origen":"compania","tipo_original":"FAC","tipo_normalizado":"factura","moneda":"ARS","signo_ars":1,"signo_usd":0}'::jsonb;
 actor uuid:='10000000-0000-0000-0000-000000000001'; cuenta uuid:='50000000-0000-0000-0000-000000000001'; cp uuid:='30000000-0000-0000-0000-000000000001'; ej uuid:='90000000-0000-0000-0000-000000000001'; ev uuid:='91000000-0000-0000-0000-000000000001';
BEGIN
 FOREACH p IN ARRAY ARRAY['71000000-0000-0000-0000-000000000001','71000000-0000-0000-0000-000000000002','71000000-0000-0000-0000-000000000003','71000000-0000-0000-0000-000000000005']::uuid[] LOOP
  PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000001','cerrado_operativo','fixture');
  PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000002','aprobado','fixture');
 END LOOP;
 votes:=public.d008_votos_clasificacion('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',2026,5);
 IF jsonb_array_length(votes)<>11 THEN RAISE EXCEPTION 'Expected 11 earlier signed period observations, got %',votes; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(votes) v WHERE v ? 'comprobante_raw' OR (v->>'tipo_original'='FAC' AND v->>'causa'<>'posterior_contraparte') OR (v->>'tipo_original'='EXT' AND v->>'causa'<>'posterior_msu')) THEN RAISE EXCEPTION 'Wrong projection'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(votes) v WHERE v->>'tipo_original'='EXT')<>3 THEN RAISE EXCEPTION 'Correct external history missing'; END IF;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_msu','aceptar');
  RAISE EXCEPTION 'Legacy cause allowed in new feedback';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'ext_1',patron||'{"origen":"contraparte","tipo_original":"BLOCK"}'::jsonb,'pendiente_msu','aceptar');
  RAISE EXCEPTION 'Legacy-contaminated pattern accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- Independent execution confirms the corrected external cause also reaches audit.
 IF public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000004','90000000-0000-0000-0000-000000000002','ext_2',patron||'{"origen":"contraparte","tipo_original":"EXT"}'::jsonb,'posterior_msu','aceptar')<>'91000000-0000-0000-0000-000000000004'::uuid THEN RAISE EXCEPTION 'External feedback denied'; END IF;
 -- Server revalidates suggestion and writes exactly one intent for the same event ID.
 IF public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_contraparte','aceptar')<>ev THEN RAISE EXCEPTION 'Wrong event acknowledgment'; END IF;
 PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_contraparte','aceptar');
 PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000002',ej,'cmp_2',patron,'posterior_contraparte','rechazar');
 IF (SELECT count(*) FROM public.audit_log WHERE entidad_id=ej)<>2 OR NOT EXISTS (
  SELECT 1 FROM public.audit_log WHERE id=ev AND usuario_id=actor AND grupo_id='20000000-0000-0000-0000-000000000001'
  AND accion='aprendizaje_intencion_aceptar' AND metadata->>'version'='D008.1' AND metadata->>'periodos'='3'
  AND metadata->>'naturaleza'='intencion_borrador_no_aprobacion' AND length(metadata->>'evidencia_hash')=64
  AND NOT (metadata ? 'movimiento') AND NOT (metadata ? 'patron')
 ) THEN RAISE EXCEPTION 'Feedback trace or dedup invalid'; END IF;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_contraparte','rechazar');
  RAISE EXCEPTION 'Reused ID accepted for conflicting feedback';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000003',ej,'cmp_1',patron,'no_contraparte','aceptar');
  RAISE EXCEPTION 'Forged cause accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM public.d008_registrar_feedback('10000000-0000-0000-0000-000000000003',cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_contraparte','aceptar');
  RAISE EXCEPTION 'Foreign actor wrote feedback';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 FOREACH p IN ARRAY ARRAY['10000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000005']::uuid[] LOOP
  BEGIN
   PERFORM public.d008_votos_clasificacion(p,'50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',2026,5);
   RAISE EXCEPTION 'Unauthorized actor allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 END LOOP;
 BEGIN
  PERFORM public.d008_votos_clasificacion('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001',2026,5);
  RAISE EXCEPTION 'Unknown account allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.d002_transicion_conciliacion('71000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000002','reabierto','fixture correction');
 IF jsonb_array_length(public.d008_votos_clasificacion('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',2026,5))<>7 THEN RAISE EXCEPTION 'Reopened evidence counted'; END IF;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000003',ej,'cmp_1',patron,'posterior_contraparte','aceptar');
  RAISE EXCEPTION 'Stale feedback accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.audit_log WHERE entidad_id=ej)<>2 THEN RAISE EXCEPTION 'Denied intent persisted'; END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.movimientos WHERE (id='92000000-0000-0000-0000-000000000001' AND origen='contraparte' AND estado_conciliacion='posterior_contraparte' AND importe_ars=111)
 OR (id='92000000-0000-0000-0000-000000000002' AND origen='compania' AND estado_conciliacion='posterior_msu' AND importe_ars=222))<>2 THEN RAISE EXCEPTION 'Legacy evidence changed'; END IF;

 IF has_function_privilege('anon','public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer)','EXECUTE') OR has_function_privilege('authenticated','public.d008_votos_clasificacion(uuid,uuid,uuid,integer,integer)','EXECUTE') THEN RAISE EXCEPTION 'Direct client grant'; END IF;
 IF has_function_privilege('anon','public.d008_registrar_feedback(uuid,uuid,uuid,integer,integer,uuid,uuid,text,jsonb,text,text)','EXECUTE') OR has_function_privilege('authenticated','public.d008_registrar_feedback(uuid,uuid,uuid,integer,integer,uuid,uuid,text,jsonb,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Direct feedback grant'; END IF;
END $$;
UPDATE public.grupos_trabajo SET activo=false WHERE id='20000000-0000-0000-0000-000000000001';
SET ROLE service_role;
DO $$ BEGIN
 BEGIN
  PERFORM public.d008_votos_clasificacion('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',2026,5);
  RAISE EXCEPTION 'Suspended group allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'D008 PASS: signed historical periods, deduplication, unapproved/current/reopened exclusion, actor/account/group isolation and service grants' AS evidence;
SELECT 'D008.1 PASS: service-only scoped intent, evidence hash, deduplication, forged and stale cause denial, no extra audit writes' AS evidence;

SELECT 'D008 POSTERIORIDAD PASS: new writes guarded; both sides projected; legacy conflict denied; historical data preserved' AS evidence;
\ir posterioridad-rollback.sql
DO $$ BEGIN
 IF to_regprocedure('public.d008_validar_causa_nueva()') IS NOT NULL THEN RAISE EXCEPTION 'Rollback function remains'; END IF;
 IF EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='d008_validar_causa_nueva' AND tgrelid='public.movimientos'::regclass) THEN RAISE EXCEPTION 'Rollback trigger remains'; END IF;
 IF (SELECT count(*) FROM public.movimientos WHERE id IN ('92000000-0000-0000-0000-000000000001','92000000-0000-0000-0000-000000000002'))<>2 THEN RAISE EXCEPTION 'Rollback altered historical data'; END IF;
END $$;
SELECT 'D008 POSTERIORIDAD ROLLBACK PASS: removed guard only' AS evidence;
