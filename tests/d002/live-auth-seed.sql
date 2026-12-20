\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'postgres' OR inet_server_addr() IS NULL THEN RAISE EXCEPTION 'Unexpected local database'; END IF; END $$;
CREATE TABLE public.usuarios(id uuid PRIMARY KEY REFERENCES auth.users(id), grupo_id uuid NOT NULL, rol text NOT NULL, activo boolean NOT NULL, primer_login boolean NOT NULL DEFAULT true, updated_at timestamptz);
CREATE TABLE public.audit_log(usuario_id uuid, grupo_id uuid);
CREATE FUNCTION public.get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT grupo_id FROM public.usuarios WHERE id=auth.uid() $$;
CREATE FUNCTION public.get_mi_rol() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT rol FROM public.usuarios WHERE id=auth.uid() $$;
ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.usuarios,public.audit_log FROM anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.usuarios TO authenticated;
GRANT INSERT ON public.audit_log TO authenticated;
GRANT ALL ON public.usuarios,public.audit_log TO service_role;
CREATE POLICY usuarios_select ON public.usuarios FOR SELECT TO authenticated USING(grupo_id=public.get_mi_grupo_id());
CREATE POLICY usuarios_insert ON public.usuarios FOR INSERT TO authenticated WITH CHECK(grupo_id=public.get_mi_grupo_id());
CREATE POLICY usuarios_update ON public.usuarios FOR UPDATE TO authenticated USING(grupo_id=public.get_mi_grupo_id());
CREATE POLICY audit_log_insert ON public.audit_log FOR INSERT TO authenticated WITH CHECK(grupo_id=public.get_mi_grupo_id());
\ir identity-hardening.sql
CREATE FUNCTION public.d002_completar_primer_login(p_actor uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 UPDATE public.usuarios SET primer_login=false,updated_at=now() WHERE id=p_actor AND activo IS TRUE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.d002_completar_primer_login(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_completar_primer_login(uuid) TO service_role;

NOTIFY pgrst, 'reload schema';
