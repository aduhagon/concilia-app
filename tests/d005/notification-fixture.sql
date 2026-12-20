-- Disposable browser DB only; notification shape verified from catalog, not a complete production clone.
CREATE TABLE public.notificaciones(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),usuario_id uuid NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,tipo text NOT NULL,titulo text NOT NULL,mensaje text NOT NULL,leida boolean NOT NULL DEFAULT false,conciliacion_id uuid REFERENCES public.conciliaciones(id) ON DELETE CASCADE,origen_id uuid REFERENCES public.usuarios(id) ON DELETE SET NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE FUNCTION public.crear_notificaciones_cierre(uuid,uuid,text,text,text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
CREATE FUNCTION public.crear_notificacion_aprobacion(uuid,uuid,text,text,text,uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
CREATE FUNCTION public.crear_notificacion_reapertura(uuid,uuid,text,text,text,uuid,text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN NULL; END $$;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.notificaciones TO authenticated,service_role;
\ir notification-hardening.sql
DO $$ BEGIN
 IF has_function_privilege('authenticated','public.crear_notificaciones_cierre(uuid,uuid,text,text,text)','EXECUTE') OR has_function_privilege('authenticated','public.crear_notificacion_aprobacion(uuid,uuid,text,text,text,uuid)','EXECUTE') OR has_function_privilege('authenticated','public.crear_notificacion_reapertura(uuid,uuid,text,text,text,uuid,text)','EXECUTE') OR has_table_privilege('authenticated','public.notificaciones','INSERT') OR has_column_privilege('authenticated','public.notificaciones','mensaje','UPDATE') OR NOT has_column_privilege('authenticated','public.notificaciones','leida','UPDATE') THEN RAISE EXCEPTION 'Notification grant regression'; END IF;
END $$;
