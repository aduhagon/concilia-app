\set ON_ERROR_STOP on
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE TABLE usuarios(id uuid PRIMARY KEY, grupo_id uuid NOT NULL, rol text NOT NULL, activo boolean NOT NULL);
CREATE TABLE audit_log(usuario_id uuid, grupo_id uuid);
CREATE FUNCTION get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER AS $$ SELECT grupo_id FROM public.usuarios WHERE id=auth.uid() $$;
CREATE FUNCTION get_mi_rol() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER AS $$ SELECT rol FROM public.usuarios WHERE id=auth.uid() $$;
ALTER TABLE usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE ON usuarios TO authenticated;
GRANT INSERT ON audit_log TO authenticated;
CREATE POLICY usuarios_select ON usuarios FOR SELECT TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_insert ON usuarios FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_update ON usuarios FOR UPDATE TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY audit_log_insert ON audit_log FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
INSERT INTO usuarios VALUES
('00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','operativo',true),
('00000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','admin',true),
('00000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000002','operativo',true),
('00000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001','operativo',false);
\ir identity-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
DO $$ BEGIN
 UPDATE usuarios SET rol='admin' WHERE id=auth.uid();
 IF FOUND THEN RAISE EXCEPTION 'S01 escalation'; END IF;
 BEGIN
 INSERT INTO audit_log VALUES ('00000000-0000-0000-0000-000000000002',get_mi_grupo_id());
 RAISE EXCEPTION 'S07 forged actor accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 INSERT INTO audit_log VALUES(auth.uid(),get_mi_grupo_id());
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM usuarios) OR get_mi_rol() IS NOT NULL THEN RAISE EXCEPTION 'S02 inactive access'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
DO $$ BEGIN
 UPDATE usuarios SET rol='supervisor' WHERE id='00000000-0000-0000-0000-000000000003';
 IF FOUND THEN RAISE EXCEPTION 'S03 cross group'; END IF;
 UPDATE usuarios SET rol='supervisor' WHERE id='00000000-0000-0000-0000-000000000001';
 IF NOT FOUND THEN RAISE EXCEPTION 'S01 authorized update failed'; END IF;
END $$;
RESET ROLE;
SELECT 'identity fixture assertions passed' AS result;
