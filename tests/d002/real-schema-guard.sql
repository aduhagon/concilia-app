-- Candidate only. Requires integration with authorized server-side reopening.
BEGIN;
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
COMMIT;
