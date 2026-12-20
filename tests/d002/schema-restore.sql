-- Synthetic backup recovery only. Never execute against any other database.
\set ON_ERROR_STOP on
DO $test$
DECLARE p uuid:='70000000-0000-0000-0000-000000000001'; digest text;
BEGIN
 IF current_database()<>'d002_schema_restore' THEN RAISE EXCEPTION 'Unexpected restore target'; END IF;
 digest:=public.d002_evidence_hash(p);
 IF (SELECT count(*) FROM public.conciliaciones WHERE id=p AND estado='aprobado')<>1
 OR (SELECT count(*) FROM public.movimientos WHERE conciliacion_id=p)<>5
 OR (SELECT count(*) FROM public.archivos_fuente WHERE conciliacion_id=p)<>2
 OR (SELECT count(*) FROM public.matches_agrupados WHERE conciliacion_id=p)<>1
 OR (SELECT count(*) FROM public.motor_decisiones WHERE conciliacion_id=p)<>1
 OR (SELECT count(*) FROM public.firmas_conciliacion WHERE conciliacion_id=p)<>4
 OR (SELECT count(*) FROM public.conciliacion_historial WHERE conciliacion_id=p)<>5
 OR (SELECT count(*) FROM public.audit_log WHERE entidad_id=p)<>6
 OR digest IS NULL
 OR NOT EXISTS(SELECT 1 FROM public.firmas_conciliacion WHERE conciliacion_id=p AND tipo_firma='aprobacion_supervisor' AND hash_contenido=digest)
 THEN RAISE EXCEPTION 'Recovered evidence incomplete or inconsistent'; END IF;
 IF has_function_privilege('authenticated','public.d002_transicion_conciliacion(uuid,uuid,text,text)','EXECUTE')
 OR has_function_privilege('authenticated','public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Recovered privileges failed'; END IF;
END $test$;
SET ROLE authenticated;
DO $$ BEGIN
 BEGIN UPDATE public.movimientos SET importe_ars=999; RAISE EXCEPTION 'Recovered approved data editable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'Synthetic pg_dump/pg_restore recovered evidence, integrity, privileges and immutability' AS result;
