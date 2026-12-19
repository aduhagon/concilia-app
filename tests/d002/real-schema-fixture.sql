-- Synthetic subset matching production column names; no production data.
CREATE TABLE conciliaciones(id uuid PRIMARY KEY, estado text);
CREATE TABLE firmas_conciliacion(id uuid PRIMARY KEY, conciliacion_id uuid);
CREATE TABLE conciliacion_historial(id uuid PRIMARY KEY, conciliacion_id uuid);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 EXECUTE format('CREATE TABLE public.%I(id uuid PRIMARY KEY, conciliacion_id uuid REFERENCES public.conciliaciones(id), payload text)',t);
 EXECUTE format('INSERT INTO public.%I VALUES (gen_random_uuid(),NULL,''fixture'')',t);
 END LOOP;
END $$;
INSERT INTO conciliaciones VALUES ('20000000-0000-0000-0000-000000000001','finalizada'),('20000000-0000-0000-0000-000000000002','finalizada');
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 EXECUTE format('UPDATE public.%I SET conciliacion_id=$1',t) USING '20000000-0000-0000-0000-000000000001'::uuid;
 END LOOP;
END $$;
UPDATE conciliaciones SET estado='aprobado' WHERE id='20000000-0000-0000-0000-000000000001';
GRANT INSERT,UPDATE,DELETE ON firmas_conciliacion,conciliacion_historial TO authenticated,anon;
\ir real-schema-guard.sql
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 BEGIN EXECUTE format('UPDATE public.%I SET payload=''tampered''',t); RAISE EXCEPTION 'Guard failed for %',t; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN EXECUTE format('DELETE FROM public.%I',t); RAISE EXCEPTION 'Delete guard failed for %',t; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 EXECUTE format('INSERT INTO public.%I VALUES(gen_random_uuid(),$1,''allowed'')',t) USING '20000000-0000-0000-0000-000000000002'::uuid;
 END LOOP;
 IF has_table_privilege('authenticated','public.firmas_conciliacion','INSERT') OR has_table_privilege('authenticated','public.conciliacion_historial','INSERT') THEN RAISE EXCEPTION 'Direct evidence grant remains'; END IF;
END $$;
SELECT 'actual-name guard candidate passed' AS result;
