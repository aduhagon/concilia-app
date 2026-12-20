-- D005 candidate only; apply after D002. Do not run on production without explicit authorization.
BEGIN;
-- Old browser-callable notification endpoints must not accept forged actors or recipients.
REVOKE EXECUTE ON FUNCTION public.crear_notificaciones_cierre(uuid,uuid,text,text,text) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.crear_notificacion_aprobacion(uuid,uuid,text,text,text,uuid) FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.crear_notificacion_reapertura(uuid,uuid,text,text,text,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE ON public.notificaciones FROM PUBLIC,anon,authenticated;
GRANT UPDATE(leida) ON public.notificaciones TO authenticated;
-- The existing per-user SELECT and UPDATE RLS policies remain required.
CREATE FUNCTION public.d005_notificar_transicion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE r record; actor record; titulo text; tipo text;
BEGIN
 IF NEW.accion NOT IN ('cerrado_operativo','aprobado','reabierto') THEN RETURN NEW; END IF;
 SELECT c.id,c.estado,c.usuario_id,c.cerrado_por,c.aprobado_por,c.reabierto_por,c.periodo_label,p.grupo_id,p.nombre
 INTO r FROM public.conciliaciones c JOIN public.contrapartes p ON p.id=c.contraparte_id WHERE c.id=NEW.conciliacion_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing reconciliation' USING ERRCODE='42501'; END IF;
 SELECT u.id,u.nombre,u.grupo_id,u.rol INTO actor FROM public.usuarios u WHERE u.id=NEW.usuario_id AND u.activo IS TRUE AND u.primer_login IS FALSE;
 IF NOT FOUND OR actor.grupo_id IS DISTINCT FROM r.grupo_id OR r.estado IS DISTINCT FROM NEW.estado_nuevo OR NEW.accion IS DISTINCT FROM NEW.estado_nuevo THEN
  RAISE EXCEPTION 'Notification scope denied' USING ERRCODE='42501';
 END IF;
 IF NEW.accion='cerrado_operativo' THEN
  IF r.cerrado_por IS DISTINCT FROM actor.id OR NEW.estado_anterior NOT IN ('finalizada','reabierto') THEN RAISE EXCEPTION 'Invalid closure evidence' USING ERRCODE='42501'; END IF;
  INSERT INTO public.notificaciones(usuario_id,tipo,titulo,mensaje,conciliacion_id,origen_id)
  SELECT u.id,'conciliacion_cerrada','Conciliación lista para aprobar',actor.nombre||' cerró la conciliación de '||r.nombre||' · '||coalesce(r.periodo_label,'sin período'),r.id,actor.id
  FROM public.usuarios u WHERE u.grupo_id=r.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE AND u.rol IN ('admin','supervisor') AND u.id<>actor.id AND u.id IS DISTINCT FROM r.usuario_id;
 ELSE
  IF actor.rol NOT IN ('admin','supervisor') OR (NEW.accion='aprobado' AND (r.aprobado_por IS DISTINCT FROM actor.id::text OR NEW.estado_anterior<>'cerrado_operativo')) OR (NEW.accion='reabierto' AND (r.reabierto_por IS DISTINCT FROM actor.id OR NEW.estado_anterior NOT IN ('aprobado','cerrado_operativo'))) THEN RAISE EXCEPTION 'Invalid supervisor evidence' USING ERRCODE='42501'; END IF;
  tipo:=CASE WHEN NEW.accion='aprobado' THEN 'conciliacion_aprobada' ELSE 'conciliacion_reabierta' END;
  titulo:=CASE WHEN NEW.accion='aprobado' THEN 'Conciliación aprobada' ELSE 'Conciliación reabierta' END;
  INSERT INTO public.notificaciones(usuario_id,tipo,titulo,mensaje,conciliacion_id,origen_id)
  SELECT u.id,tipo,titulo,actor.nombre||' · '||titulo||' · '||r.nombre||' · '||coalesce(r.periodo_label,'sin período'),r.id,actor.id
  FROM public.usuarios u WHERE u.id=r.usuario_id AND u.grupo_id=r.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.d005_notificar_transicion() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d005_notificar_transicion() TO service_role;
CREATE TRIGGER d005_notificar_transicion AFTER INSERT ON public.conciliacion_historial FOR EACH ROW EXECUTE FUNCTION public.d005_notificar_transicion();
COMMIT;
