-- Candidate: validate persisted group amounts and prevent cross-use with individual decisions.
BEGIN;
CREATE FUNCTION public.d005_verify_group_amounts() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
DECLARE n bigint; a numeric; u numeric; a1 numeric; u1 numeric;
BEGIN
 IF NEW.estado IS DISTINCT FROM 'aceptado' THEN RETURN NEW; END IF;
 IF coalesce(cardinality(NEW.movs_lado_n),0)<2 OR cardinality(NEW.movs_lado_n)>5 THEN RAISE EXCEPTION 'Invalid group size' USING ERRCODE='22023'; END IF;
 SELECT count(*),sum(abs(importe_ars)),sum(abs(importe_usd)) INTO n,a,u FROM public.movimientos WHERE conciliacion_id=NEW.conciliacion_id AND id=ANY(NEW.movs_lado_n) AND estado_conciliacion='conciliado';
 SELECT abs(importe_ars),abs(importe_usd) INTO a1,u1 FROM public.movimientos WHERE conciliacion_id=NEW.conciliacion_id AND id=NEW.mov_lado_1 AND estado_conciliacion='conciliado';
 IF n<>cardinality(NEW.movs_lado_n) OR a IS NULL OR u IS NULL OR a1 IS NULL OR u1 IS NULL
 OR NEW.total_lado_n_ars IS NULL OR NEW.total_lado_n_usd IS NULL OR NEW.importe_lado_1_ars IS NULL OR NEW.importe_lado_1_usd IS NULL OR NEW.diferencia_ars IS NULL OR NEW.diferencia_usd IS NULL
 OR abs(NEW.total_lado_n_ars-a)>0.0001 OR abs(NEW.total_lado_n_usd-u)>0.0001 OR abs(NEW.importe_lado_1_ars-a1)>0.0001 OR abs(NEW.importe_lado_1_usd-u1)>0.0001 OR abs(NEW.diferencia_ars-(a-a1))>0.0001 OR abs(NEW.diferencia_usd-(u-u1))>0.0001 THEN
 RAISE EXCEPTION 'Grouped amounts disagree with persisted movements' USING ERRCODE='22023'; END IF;
 IF EXISTS (
 SELECT 1 FROM public.movimientos m CROSS JOIN public.movimientos o
 WHERE m.conciliacion_id=NEW.conciliacion_id AND o.conciliacion_id=NEW.conciliacion_id
 AND m.id=ANY(NEW.movs_lado_n) AND o.id=NEW.mov_lado_1
 AND (m.importe_ars IS NULL OR m.importe_usd IS NULL OR o.importe_ars IS NULL OR o.importe_usd IS NULL
 OR m.importe_ars::text IN ('NaN','Infinity','-Infinity') OR m.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR o.importe_ars::text IN ('NaN','Infinity','-Infinity') OR o.importe_usd::text IN ('NaN','Infinity','-Infinity')
 OR (m.moneda IS NOT NULL AND o.moneda IS NOT NULL AND m.moneda<>o.moneda)
 OR (coalesce(m.moneda='USD',false) OR m.importe_usd<>0) IS DISTINCT FROM (coalesce(o.moneda='USD',false) OR o.importe_usd<>0)
 OR (m.moneda='USD' AND m.importe_usd=0) OR (o.moneda='USD' AND o.importe_usd=0)
 OR (m.importe_ars<>0 AND o.importe_ars<>0 AND sign(m.importe_ars)<>sign(o.importe_ars))
 OR (m.importe_usd<>0 AND o.importe_usd<>0 AND sign(m.importe_usd)<>sign(o.importe_usd)))
 ) THEN RAISE EXCEPTION 'Incompatible group currencies or signs' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.motor_decisiones d WHERE d.conciliacion_id=NEW.conciliacion_id AND (d.mov_compania_id=ANY(array_append(NEW.movs_lado_n,NEW.mov_lado_1)) OR d.mov_contraparte_id=ANY(array_append(NEW.movs_lado_n,NEW.mov_lado_1)))) THEN RAISE EXCEPTION 'Grouped movement already used in individual decision' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_verify_group_amounts BEFORE INSERT OR UPDATE ON public.matches_agrupados FOR EACH ROW EXECUTE FUNCTION public.d005_verify_group_amounts();
CREATE FUNCTION public.d005_verify_decision_group_overlap() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF EXISTS(SELECT 1 FROM public.matches_agrupados g WHERE g.conciliacion_id=NEW.conciliacion_id AND g.estado='aceptado' AND (NEW.mov_compania_id=ANY(array_append(g.movs_lado_n,g.mov_lado_1)) OR NEW.mov_contraparte_id=ANY(array_append(g.movs_lado_n,g.mov_lado_1)))) THEN RAISE EXCEPTION 'Individual decision reuses grouped movement' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_verify_decision_group_overlap BEFORE INSERT OR UPDATE ON public.motor_decisiones FOR EACH ROW EXECUTE FUNCTION public.d005_verify_decision_group_overlap();
COMMIT;
