-- Draft only. Existing historical codes and signatures are not rewritten.
BEGIN;
CREATE FUNCTION public.d008_validar_causa_nueva() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $fn$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.origen IS NOT DISTINCT FROM OLD.origen AND NEW.estado_conciliacion IS NOT DISTINCT FROM OLD.estado_conciliacion THEN
   RETURN NEW;
  END IF;
 END IF;
 IF (NEW.origen='compania' AND NEW.estado_conciliacion IN ('posterior_msu','pendiente_msu'))
 OR (NEW.origen='contraparte' AND NEW.estado_conciliacion IN ('posterior_contraparte','no_contraparte')) THEN
  RAISE EXCEPTION 'Incompatible origin and pending cause' USING ERRCODE='22023';
 END IF;
 RETURN NEW;
END $fn$;
REVOKE ALL ON FUNCTION public.d008_validar_causa_nueva() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d008_validar_causa_nueva() TO service_role;
CREATE TRIGGER d008_validar_causa_nueva BEFORE INSERT OR UPDATE OF origen,estado_conciliacion
ON public.movimientos FOR EACH ROW EXECUTE FUNCTION public.d008_validar_causa_nueva();
COMMIT;
