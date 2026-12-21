-- Disposable database after browser seed.
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE TABLE public.invitaciones(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),grupo_id uuid NOT NULL,creado_por uuid,email text NOT NULL,nombre text NOT NULL,rol text NOT NULL,token text NOT NULL,expira_at timestamptz NOT NULL,usado boolean NOT NULL DEFAULT false);
ALTER TABLE public.invitaciones ENABLE ROW LEVEL SECURITY;
CREATE POLICY invitaciones_select ON public.invitaciones FOR SELECT TO authenticated USING(true);
CREATE POLICY invitaciones_insert ON public.invitaciones FOR INSERT TO authenticated WITH CHECK(true);
CREATE POLICY invitaciones_update ON public.invitaciones FOR UPDATE TO authenticated USING(true);
GRANT SELECT,INSERT,UPDATE,DELETE ON public.invitaciones TO authenticated,service_role;
ALTER ROLE service_role BYPASSRLS;
\ir invitation-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',false);
INSERT INTO public.invitaciones(grupo_id,creado_por,email,nombre,rol,token,expira_at)
VALUES ('20000000-0000-0000-0000-000000000001',auth.uid(),'test@example.invalid','Synthetic','operativo',repeat('a',64),now()+interval '48 hours');
DO $$ BEGIN
 BEGIN
 INSERT INTO public.invitaciones(grupo_id,creado_por,email,nombre,rol,token,expira_at) VALUES ('20000000-0000-0000-0000-000000000001',auth.uid(),'test@example.invalid','Synthetic','admin',repeat('b',64),now()+interval '48 hours');
 RAISE EXCEPTION 'Unexpected admin invitation';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
 INSERT INTO public.invitaciones(grupo_id,creado_por,email,nombre,rol,token,expira_at) VALUES ('20000000-0000-0000-0000-000000000002',auth.uid(),'test@example.invalid','Synthetic','operativo',repeat('c',64),now()+interval '48 hours');
 RAISE EXCEPTION 'Unexpected cross group invitation';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF has_column_privilege('authenticated','public.invitaciones','rol','UPDATE') THEN RAISE EXCEPTION 'Role mutable'; END IF;
END $$;
RESET ROLE;
UPDATE public.usuarios SET activo=false WHERE id='10000000-0000-0000-0000-000000000002';
SET ROLE service_role;
DO $$ BEGIN
 BEGIN UPDATE public.invitaciones SET usado=true WHERE token=repeat('a',64); RAISE EXCEPTION 'Unexpected stale issuer claim'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
UPDATE public.usuarios SET activo=true WHERE id='10000000-0000-0000-0000-000000000002';
SET ROLE service_role;
UPDATE public.invitaciones SET usado=true WHERE token=repeat('a',64);
RESET ROLE;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM public.invitaciones WHERE token=repeat('a',64) AND usado) THEN RAISE EXCEPTION 'Valid claim missing'; END IF; END $$;
