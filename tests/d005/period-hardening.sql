-- D005 candidate after D002/D005 security migrations. Do not apply to production.
BEGIN;
CREATE OR REPLACE FUNCTION public.cerrar_periodo(p_periodo_id uuid,p_observacion text DEFAULT NULL::text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $close$
DECLARE p public.periodos%ROWTYPE; total bigint; aprobadas bigint;
BEGIN
 IF public.get_mi_rol() IS NULL OR public.get_mi_rol() NOT IN ('admin','supervisor') THEN
 RETURN jsonb_build_object('ok',false,'error','Sin permisos para cerrar períodos'); END IF;
 SELECT * INTO p FROM public.periodos WHERE id=p_periodo_id AND grupo_id=public.get_mi_grupo_id() FOR UPDATE;
 IF NOT FOUND OR p.estado IS DISTINCT FROM 'abierto' THEN RETURN jsonb_build_object('ok',false,'error','Período no disponible'); END IF;
 SELECT count(*),count(*) FILTER(WHERE estado='aprobado') INTO total,aprobadas FROM public.conciliaciones WHERE periodo_id=p.id;
 IF total=0 OR aprobadas<>total THEN RETURN jsonb_build_object('ok',false,'error','Se requieren conciliaciones y todas deben estar aprobadas','total',total,'aprobadas',aprobadas); END IF;
 UPDATE public.periodos SET estado='cerrado',updated_at=now() WHERE id=p.id;
 INSERT INTO public.audit_log(grupo_id,usuario_id,accion,entidad,entidad_id,metadata)
 VALUES(p.grupo_id,auth.uid(),'periodo_cerrado','periodos',p.id,jsonb_build_object('observacion',coalesce(p_observacion,'Cierre de período: '||p.label),'total',total,'aprobadas',aprobadas));
 RETURN jsonb_build_object('ok',true,'label',p.label,'total',total,'aprobadas',aprobadas,'pct_aprobado',100);
END $close$;
REVOKE ALL ON FUNCTION public.cerrar_periodo(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.cerrar_periodo(uuid,text) TO authenticated;
-- Lock the same period row on any insert or state transition, including reopening.
CREATE FUNCTION public.d005_guard_periodo_conciliacion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
DECLARE status text;
BEGIN
 IF TG_OP='UPDATE' AND NEW.periodo_id IS DISTINCT FROM OLD.periodo_id THEN RAISE EXCEPTION 'Period immutable' USING ERRCODE='42501'; END IF;
 IF NEW.periodo_id IS NULL THEN RAISE EXCEPTION 'Period required' USING ERRCODE='42501'; END IF;
 SELECT estado INTO status FROM public.periodos WHERE id=NEW.periodo_id FOR SHARE;
 IF status IS DISTINCT FROM 'abierto' THEN RAISE EXCEPTION 'Period closed or unavailable' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_periodo_conciliacion BEFORE INSERT OR UPDATE OF estado,periodo_id ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.d005_guard_periodo_conciliacion();
CREATE FUNCTION public.d005_guard_periodo_estado() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $guard$
BEGIN
 IF current_user IN ('anon','authenticated','service_role') AND NEW.estado IS DISTINCT FROM OLD.estado THEN RAISE EXCEPTION 'Period status requires trusted RPC' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $guard$;
CREATE TRIGGER d005_guard_periodo_estado BEFORE UPDATE OF estado ON public.periodos FOR EACH ROW EXECUTE FUNCTION public.d005_guard_periodo_estado();
COMMIT;
