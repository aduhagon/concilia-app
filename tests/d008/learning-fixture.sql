\set ON_ERROR_STOP on
\ir ../d002/browser-seed.sql
ALTER TABLE public.grupos_trabajo ADD COLUMN activo boolean NOT NULL DEFAULT true;
\ir learning-candidate.sql
\ir feedback-candidate.sql
INSERT INTO public.periodos (id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado)
SELECT ('61000000-0000-0000-0000-00000000000'||n)::uuid,'20000000-0000-0000-0000-000000000001','D008 synthetic '||n,2026,n,make_date(2026,n,1), (make_date(2026,n,1)+interval '1 month - 1 day')::date,'abierto' FROM generate_series(1,5)n;
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado)
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',('61000000-0000-0000-0000-00000000000'||n)::uuid,'finalizada' FROM generate_series(1,5)n;
INSERT INTO public.movimientos(conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
SELECT ('71000000-0000-0000-0000-00000000000'||n)::uuid,'compania','FAC','factura','ARS',100,0,'posterior_msu' FROM generate_series(1,5)n;
-- Duplicate evidence in one period does not count as a second vote.
INSERT INTO public.movimientos(conciliacion_id,origen,tipo_original,tipo_normalizado,moneda,importe_ars,importe_usd,estado_conciliacion)
VALUES('71000000-0000-0000-0000-000000000001','compania','FAC','factura','ARS',200,0,'posterior_msu');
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
 IF jsonb_array_length(votes)<>3 THEN RAISE EXCEPTION 'Expected 3 earlier signed period votes, got %',votes; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(votes) v WHERE v->>'causa'<>'posterior_msu' OR v ? 'comprobante_raw') THEN RAISE EXCEPTION 'Wrong projection'; END IF;
 -- Server revalidates suggestion and writes exactly one intent for the same event ID.
 IF public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_msu','aceptar')<>ev THEN RAISE EXCEPTION 'Wrong event acknowledgment'; END IF;
 PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_msu','aceptar');
 PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000002',ej,'cmp_2',patron,'posterior_msu','rechazar');
 IF (SELECT count(*) FROM public.audit_log WHERE entidad_id=ej)<>2 OR NOT EXISTS (
  SELECT 1 FROM public.audit_log WHERE id=ev AND usuario_id=actor AND grupo_id='20000000-0000-0000-0000-000000000001'
  AND accion='aprendizaje_intencion_aceptar' AND metadata->>'version'='D008.1' AND metadata->>'periodos'='3'
  AND metadata->>'naturaleza'='intencion_borrador_no_aprobacion' AND length(metadata->>'evidencia_hash')=64
  AND NOT (metadata ? 'movimiento') AND NOT (metadata ? 'patron')
 ) THEN RAISE EXCEPTION 'Feedback trace or dedup invalid'; END IF;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_msu','rechazar');
  RAISE EXCEPTION 'Reused ID accepted for conflicting feedback';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000003',ej,'cmp_1',patron,'no_contraparte','aceptar');
  RAISE EXCEPTION 'Forged cause accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM public.d008_registrar_feedback('10000000-0000-0000-0000-000000000003',cuenta,cp,2026,5,ev,ej,'cmp_1',patron,'posterior_msu','aceptar');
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
 IF jsonb_array_length(public.d008_votos_clasificacion('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',2026,5))<>2 THEN RAISE EXCEPTION 'Reopened evidence counted'; END IF;
 BEGIN
  PERFORM public.d008_registrar_feedback(actor,cuenta,cp,2026,5,'91000000-0000-0000-0000-000000000003',ej,'cmp_1',patron,'posterior_msu','aceptar');
  RAISE EXCEPTION 'Stale feedback accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.audit_log WHERE entidad_id=ej)<>2 THEN RAISE EXCEPTION 'Denied intent persisted'; END IF;
END $test$;
RESET ROLE;
DO $$ BEGIN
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
