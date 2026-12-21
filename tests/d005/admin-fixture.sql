\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database()<>'d005_admin_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $$;
DO $roles$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF; IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF; END $roles$;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE TABLE public.grupos_trabajo(id uuid PRIMARY KEY);
CREATE TABLE public.usuarios(id uuid PRIMARY KEY,grupo_id uuid NOT NULL REFERENCES public.grupos_trabajo(id),rol text NOT NULL,activo boolean NOT NULL,updated_at timestamptz DEFAULT now());
CREATE TABLE public.super_admins(user_id uuid PRIMARY KEY);
CREATE FUNCTION public.es_super_admin() RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$ SELECT EXISTS(SELECT 1 FROM public.super_admins WHERE user_id=auth.uid()) $$;
INSERT INTO public.grupos_trabajo VALUES ('20000000-0000-0000-0000-000000000001');
INSERT INTO public.usuarios(id,grupo_id,rol,activo) VALUES
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','admin',true),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','admin',true);
INSERT INTO public.super_admins VALUES ('90000000-0000-0000-0000-000000000001');
\ir admin-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $$ BEGIN
 BEGIN PERFORM public.set_usuario_activo('10000000-0000-0000-0000-000000000002',false); RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
