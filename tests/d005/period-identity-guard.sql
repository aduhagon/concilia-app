-- D005 candidate. Preserve period identity and prevent creation in closed state.
BEGIN;
CREATE FUNCTION public.d005_guard_period_identity() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.estado IS DISTINCT FROM 'abierto' THEN RAISE EXCEPTION 'New period must be open' USING ERRCODE='42501'; END IF;
  RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN
  IF OLD.estado IS DISTINCT FROM 'abierto' OR EXISTS(SELECT 1 FROM public.conciliaciones WHERE periodo_id=OLD.id) THEN RAISE EXCEPTION 'Period has accounting evidence' USING ERRCODE='42501'; END IF;
  RETURN OLD;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.grupo_id IS DISTINCT FROM OLD.grupo_id OR NEW.anio IS DISTINCT FROM OLD.anio OR NEW.mes IS DISTINCT FROM OLD.mes OR NEW.fecha_inicio IS DISTINCT FROM OLD.fecha_inicio OR NEW.fecha_fin IS DISTINCT FROM OLD.fecha_fin OR NEW.label IS DISTINCT FROM OLD.label THEN
  RAISE EXCEPTION 'Period identity immutable' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_period_identity BEFORE INSERT OR UPDATE OR DELETE ON public.periodos FOR EACH ROW EXECUTE FUNCTION public.d005_guard_period_identity();
REVOKE DELETE,TRUNCATE ON public.periodos FROM PUBLIC,anon,authenticated;
COMMIT;
