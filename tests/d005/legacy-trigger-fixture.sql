-- Catalog-derived legacy functions, synthetic CI only. Never execute against production.
CREATE OR REPLACE FUNCTION public.calcular_prox_alerta(categoria text, desde timestamp with time zone DEFAULT now())
 RETURNS date
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF categoria = 'A' THEN
    RETURN (desde + interval '7 days')::date;
  END IF;
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.calcular_prox_conciliacion(categoria text, desde timestamp with time zone DEFAULT now())
 RETURNS date
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  CASE categoria
    WHEN 'A' THEN RETURN (desde + interval '1 month')::date;
    WHEN 'B' THEN RETURN (desde + interval '1 month')::date;
    WHEN 'C' THEN RETURN (desde + interval '12 months')::date;
    WHEN 'D' THEN RETURN (desde + interval '12 months')::date;
    -- E y F no tienen cálculo automático
    ELSE RETURN NULL;
  END CASE;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trigger_actualizar_vencimientos()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  cat text;
BEGIN
  -- Obtener categoría de la contraparte
  SELECT categoria INTO cat
  FROM contrapartes
  WHERE id = NEW.contraparte_id;

  -- Actualizar próxima conciliación y alerta
  UPDATE contrapartes
  SET
    prox_conciliacion = calcular_prox_conciliacion(cat, NEW.created_at),
    prox_alerta = calcular_prox_alerta(cat, NEW.created_at),
    updated_at = now()
  WHERE id = NEW.contraparte_id;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validar_scope_match()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  -- Si se setea match_id, verificar que apunta a la misma conciliación
  IF NEW.match_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM movimientos m
      WHERE m.id = NEW.match_id
        AND m.conciliacion_id = NEW.conciliacion_id
    ) THEN
      RAISE EXCEPTION 'Match cruza conciliaciones distintas: mov % apunta a mov % de otra conciliación', NEW.id, NEW.match_id;
    END IF;

    -- Verificar que orígenes sean opuestos
    IF EXISTS (
      SELECT 1 FROM movimientos m
      WHERE m.id = NEW.match_id
        AND m.origen = NEW.origen
    ) THEN
      RAISE EXCEPTION 'Match entre movimientos del mismo origen (%): no permitido', NEW.origen;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
CREATE TRIGGER trg_actualizar_vencimientos AFTER INSERT ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.trigger_actualizar_vencimientos();
CREATE TRIGGER trg_validar_scope_match BEFORE INSERT OR UPDATE OF match_id ON public.movimientos FOR EACH ROW EXECUTE FUNCTION public.validar_scope_match();
