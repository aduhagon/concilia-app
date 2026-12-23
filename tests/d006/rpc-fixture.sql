\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'd006_test' THEN RAISE EXCEPTION 'Not disposable'; END IF; END $$;
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated,anon;
CREATE TABLE public.grupos_trabajo(id uuid PRIMARY KEY,activo boolean);
CREATE TABLE public.usuarios(id uuid PRIMARY KEY,grupo_id uuid,activo boolean,primer_login boolean,rol text);
CREATE TABLE public.contrapartes(id uuid PRIMARY KEY,nombre text,cuit text,categoria text,sociedad text,tipo text,prox_conciliacion date,prox_alerta date,conciliador_id uuid,activo boolean,grupo_id uuid);
CREATE TABLE public.conciliaciones(id uuid,contraparte_id uuid,periodo_label text,diferencia_final_ars numeric,created_at timestamptz,saldo_final_compania_ars numeric,estado text);
CREATE TABLE public.reclamos(grupo_id uuid,escalado boolean,escalado_fecha timestamptz,escalado_por uuid,prioridad text,updated_at timestamptz,estado text,fecha_limite date);
CREATE FUNCTION public.get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT u.grupo_id FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id WHERE u.id=auth.uid() AND u.activo AND g.activo $$;
CREATE FUNCTION public.get_mi_rol() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT u.rol FROM public.usuarios u JOIN public.grupos_trabajo g ON g.id=u.grupo_id WHERE u.id=auth.uid() AND u.activo AND g.activo $$;
CREATE FUNCTION public.d005_lock_group_enabled(p_group uuid) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE enabled boolean;
BEGIN
 IF current_setting('role',true)='authenticated' AND NOT EXISTS(SELECT 1 FROM public.usuarios WHERE id=auth.uid() AND grupo_id=p_group AND activo IS TRUE) THEN RETURN false; END IF;
 SELECT activo INTO enabled FROM public.grupos_trabajo WHERE id=p_group FOR SHARE;
 RETURN coalesce(enabled,false);
END $$;
INSERT INTO grupos_trabajo VALUES ('20000000-0000-0000-0000-000000000001',true),('20000000-0000-0000-0000-000000000002',true),('20000000-0000-0000-0000-000000000003',false);
INSERT INTO usuarios VALUES
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',true,false,'operativo'),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001',true,false,'operativo'),
('10000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001',true,false,'supervisor'),
('10000000-0000-0000-0000-000000000004','20000000-0000-0000-0000-000000000002',true,false,'admin'),
('10000000-0000-0000-0000-000000000005','20000000-0000-0000-0000-000000000003',true,false,'admin');
INSERT INTO contrapartes(id,nombre,conciliador_id,activo,grupo_id) SELECT id,'synthetic',id,true,grupo_id FROM usuarios WHERE rol='operativo' OR rol='admin';
INSERT INTO reclamos(grupo_id,escalado,prioridad,estado,fecha_limite) SELECT id,false,'normal','abierto',current_date-1 FROM grupos_trabajo;
\ir rpc-hardening.sql
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',false);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.get_cuentas_operativo(auth.uid()))<>1 THEN RAISE EXCEPTION 'Own dashboard denied'; END IF;
 IF EXISTS(SELECT 1 FROM public.get_cuentas_operativo('10000000-0000-0000-0000-000000000002')) THEN RAISE EXCEPTION 'Other operator leaked'; END IF;
 IF EXISTS(SELECT 1 FROM public.get_cuentas_supervision()) THEN RAISE EXCEPTION 'Operator supervision leaked'; END IF;
 BEGIN PERFORM public.escalar_reclamos_vencidos(); RAISE EXCEPTION 'Operator escalation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',false);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.get_cuentas_supervision())<>2 THEN RAISE EXCEPTION 'Supervisor scope incorrect'; END IF;
 IF NOT public.d005_puede_invitar('20000000-0000-0000-0000-000000000001','operativo',auth.uid()) THEN RAISE EXCEPTION 'Valid invitation denied'; END IF;
 IF public.d005_puede_invitar('20000000-0000-0000-0000-000000000002','operativo',auth.uid()) THEN RAISE EXCEPTION 'Foreign invitation allowed'; END IF;
 IF public.escalar_reclamos_vencidos()<>1 THEN RAISE EXCEPTION 'Escalation count incorrect'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000004',false);
DO $$ BEGIN IF (SELECT count(*) FROM public.get_cuentas_supervision())<>1 THEN RAISE EXCEPTION 'Admin scope incorrect'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000005',false);
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.get_cuentas_supervision()) THEN RAISE EXCEPTION 'Suspended group read'; END IF;
 IF public.d005_puede_invitar('20000000-0000-0000-0000-000000000003','operativo',auth.uid()) THEN RAISE EXCEPTION 'Suspended invitation allowed'; END IF;
 BEGIN PERFORM public.escalar_reclamos_vencidos(); RAISE EXCEPTION 'Suspended escalation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM reclamos WHERE escalado)<>1 THEN RAISE EXCEPTION 'Foreign claims changed'; END IF;
 IF has_function_privilege('anon','public.get_cuentas_operativo(uuid)','EXECUTE') OR has_function_privilege('anon','public.get_cuentas_supervision()','EXECUTE') OR has_function_privilege('anon','public.escalar_reclamos_vencidos()','EXECUTE') OR has_function_privilege('anon','public.d005_puede_invitar(uuid,text,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Anonymous grant'; END IF;
END $$;
SELECT 'D006 RPC fixture PASS' AS evidence;
