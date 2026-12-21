\set ON_ERROR_STOP on
-- Fresh synthetic database, existing schema fixture with broad client grants.
-- Disposable browser fixture only. The identical core schema and D002 candidates are used.
\set ON_ERROR_STOP on
DO $guard$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not disposable browser fixture database'; END IF; END $guard$;
-- One isolated database for the actual candidate save, transitions and safeguards.
\set ON_ERROR_STOP on
\ir schema-shape.sql
INSERT INTO grupos_trabajo VALUES ('20000000-0000-0000-0000-000000000001'),('20000000-0000-0000-0000-000000000002');
INSERT INTO auth.users SELECT ('10000000-0000-0000-0000-00000000000'||n)::uuid FROM generate_series(1,5) n;
INSERT INTO usuarios(id,grupo_id,nombre,email,rol,primer_login,activo)
SELECT id, CASE WHEN n=3 THEN '20000000-0000-0000-0000-000000000002'::uuid ELSE '20000000-0000-0000-0000-000000000001'::uuid END,
 'Synthetic actor '||n,'fixture-'||n||'@example.invalid',CASE WHEN n=1 THEN 'operativo' ELSE 'supervisor' END,n=4,n<>5
FROM (SELECT id,row_number() OVER(ORDER BY id) n FROM auth.users) x;
INSERT INTO contrapartes(id,grupo_id,nombre,categoria) VALUES ('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Synthetic supplier','A');
INSERT INTO sociedades(id,grupo_id,nombre) VALUES ('40000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Synthetic company');
INSERT INTO cuentas_proveedor(id,contraparte_id,sociedad_id,cuenta_interna) VALUES ('50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','TEST');
INSERT INTO periodos(id,grupo_id,label,anio,mes,fecha_inicio,fecha_fin,estado) VALUES ('60000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Diciembre 2026',2026,12,'2026-12-01','2026-12-31','abierto');
GRANT SELECT,INSERT,UPDATE,DELETE ON ALL TABLES IN SCHEMA public TO service_role;
-- Deliberately broad direct client grants in this fixture: guard tests cannot pass merely due to absent privileges.
GRANT SELECT,INSERT,UPDATE,DELETE ON conciliaciones,movimientos,archivos_fuente,matches_agrupados,motor_decisiones,firmas_conciliacion,conciliacion_historial TO authenticated;

CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE TABLE public.reclamos(id uuid PRIMARY KEY,grupo_id uuid,estado text,fecha_limite date,escalado boolean,escalado_fecha timestamptz,escalado_por uuid,prioridad text,updated_at timestamptz);
INSERT INTO reclamos(id,grupo_id,estado,fecha_limite,escalado,prioridad) VALUES
('a0000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','abierto',current_date-1,false,'baja'),
('a0000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','abierto',current_date-1,false,'baja');

CREATE FUNCTION public.get_mi_grupo_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT grupo_id FROM public.usuarios WHERE id=auth.uid() $$;
CREATE FUNCTION public.get_mi_rol() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT rol FROM public.usuarios WHERE id=auth.uid() $$;
ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;
-- Mirror Supabase service_role BYPASSRLS in the disposable fixture only.
ALTER ROLE service_role BYPASSRLS;
CREATE POLICY usuarios_select ON public.usuarios FOR SELECT TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_insert ON public.usuarios FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
CREATE POLICY usuarios_update ON public.usuarios FOR UPDATE TO authenticated USING(grupo_id=get_mi_grupo_id());
CREATE POLICY audit_log_insert ON public.audit_log FOR INSERT TO authenticated WITH CHECK(grupo_id=get_mi_grupo_id());
INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,estado,resumen)
VALUES('70000000-0000-0000-0000-000000000099','10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001','finalizada','{}');
CREATE TEMP TABLE baseline_evidence AS SELECT id,to_jsonb(c) AS payload FROM public.conciliaciones c;

BEGIN;
-- Candidate for isolated testing only. Not a production migration.
CREATE OR REPLACE FUNCTION public.get_mi_grupo_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT grupo_id FROM public.usuarios WHERE id = auth.uid() AND activo IS TRUE $$;
CREATE OR REPLACE FUNCTION public.get_mi_rol()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT rol FROM public.usuarios WHERE id = auth.uid() AND activo IS TRUE $$;
REVOKE EXECUTE ON FUNCTION public.get_mi_grupo_id(), public.get_mi_rol() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_mi_grupo_id(), public.get_mi_rol() TO authenticated;
DROP POLICY usuarios_insert ON public.usuarios;
CREATE POLICY usuarios_insert ON public.usuarios FOR INSERT TO authenticated
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin');
DROP POLICY usuarios_update ON public.usuarios;
CREATE POLICY usuarios_update ON public.usuarios FOR UPDATE TO authenticated
USING (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin')
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND public.get_mi_rol() = 'admin' AND rol <> 'admin');
DROP POLICY audit_log_insert ON public.audit_log;
CREATE POLICY audit_log_insert ON public.audit_log FOR INSERT TO authenticated
WITH CHECK (grupo_id = public.get_mi_grupo_id() AND usuario_id = auth.uid());

-- Candidate only. Requires integration with authorized server-side reopening.
CREATE FUNCTION public.d002_guard_header() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE protected_states text[] := ARRAY['cerrado_operativo','aprobado','reabierto'];
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.estado=ANY(protected_states) THEN
     RAISE EXCEPTION 'Direct protected state insertion denied' USING ERRCODE='42501';
   END IF;
   RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN
   IF OLD.estado IN ('cerrado_operativo','aprobado') THEN
     RAISE EXCEPTION 'Signed reconciliation immutable' USING ERRCODE='42501';
   END IF;
   RETURN OLD;
 END IF;
 IF OLD.estado IN ('cerrado_operativo','aprobado')
    OR (NEW.estado IS DISTINCT FROM OLD.estado AND NEW.estado=ANY(protected_states)) THEN
   IF current_user='service_role' THEN
     IF OLD.estado IN ('finalizada','reabierto') AND NEW.estado='cerrado_operativo'
        AND NEW.cerrado_por IS NOT NULL AND NEW.cerrado_fecha IS NOT NULL THEN
       RETURN NEW;
     ELSIF OLD.estado='cerrado_operativo' AND NEW.estado='aprobado'
        AND NEW.aprobado_por IS NOT NULL AND NEW.aprobado_fecha IS NOT NULL THEN
       RETURN NEW;
     ELSIF OLD.estado IN ('aprobado','cerrado_operativo') AND NEW.estado='reabierto'
        AND NEW.reabierto_por IS NOT NULL AND NEW.reabierto_fecha IS NOT NULL
        AND NEW.aprobado_por IS NULL AND NEW.aprobado_fecha IS NULL
        AND NEW.cerrado_por IS NULL AND NEW.cerrado_fecha IS NULL THEN
       RETURN NEW;
     END IF;
   END IF;
   RAISE EXCEPTION 'Protected transition or signed header mutation denied' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER d002_guard_header BEFORE INSERT OR UPDATE OR DELETE ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.d002_guard_header();
CREATE FUNCTION public.d002_guard_child() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE parent_id uuid; parent_state text;
BEGIN
 FOR parent_id IN SELECT DISTINCT x FROM unnest(ARRAY[
 CASE WHEN TG_OP <> 'INSERT' THEN OLD.conciliacion_id END,
 CASE WHEN TG_OP <> 'DELETE' THEN NEW.conciliacion_id END
 ]) AS t(x) WHERE x IS NOT NULL ORDER BY x LOOP
 SELECT estado INTO parent_state FROM public.conciliaciones WHERE id=parent_id FOR UPDATE;
 IF NOT FOUND OR parent_state IS NULL OR parent_state IN ('cerrado_operativo','aprobado') THEN RAISE EXCEPTION 'Evidence mutation denied' USING ERRCODE='42501'; END IF;
 END LOOP;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['archivos_fuente','matches_agrupados','motor_decisiones','movimientos'] LOOP
 EXECUTE format('CREATE TRIGGER d002_guard_child BEFORE INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.d002_guard_child()',t);
 END LOOP;
END $$;
-- Signature and history insertion must move to a trusted transactional path before release.
REVOKE INSERT,UPDATE,DELETE ON public.firmas_conciliacion,public.conciliacion_historial FROM anon,authenticated;

-- D002 candidate: not a production migration. Requires isolated full-schema tests.
CREATE FUNCTION public.d002_guardar_conciliacion(p_id uuid,p_actor uuid,p_header jsonb,p_archivos jsonb,p_movimientos jsonb,p_agrupaciones jsonb,p_decisiones jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $save$
DECLARE u public.usuarios%ROWTYPE; h public.conciliaciones%ROWTYPE;
 a public.archivos_fuente%ROWTYPE; m public.movimientos%ROWTYPE;
 g public.matches_agrupados%ROWTYPE; d public.motor_decisiones%ROWTYPE;
 cp uuid; per uuid; item jsonb; ids uuid[] := ARRAY[]::uuid[];
BEGIN
 IF p_id IS NULL OR p_actor IS NULL OR jsonb_typeof(p_header) IS DISTINCT FROM 'object'
 OR jsonb_typeof(p_archivos) IS DISTINCT FROM 'array' OR jsonb_typeof(p_movimientos) IS DISTINCT FROM 'array'
 OR jsonb_typeof(p_agrupaciones) IS DISTINCT FROM 'array' OR jsonb_typeof(p_decisiones) IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'Invalid payload' USING ERRCODE='22023'; END IF;
 SELECT * INTO u FROM public.usuarios WHERE id=p_actor AND activo AND NOT primer_login FOR SHARE;
 IF NOT FOUND OR u.rol NOT IN ('operativo','supervisor','admin') THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
 h := jsonb_populate_record(NULL::public.conciliaciones,p_header);
 -- The existing AFTER INSERT trigger updates this counterparty. Acquire the exclusive non-key lock
 -- up front to prevent shared-to-update lock upgrades from deadlocking concurrent saves.
 SELECT id INTO cp FROM public.contrapartes WHERE id=h.contraparte_id AND grupo_id=u.grupo_id AND activo FOR NO KEY UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Counterparty denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.cuentas_proveedor c JOIN public.sociedades s ON s.id=c.sociedad_id
 WHERE c.id=h.cuenta_proveedor_id AND c.contraparte_id=cp AND c.activo AND s.grupo_id=u.grupo_id FOR SHARE OF c,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'Account denied' USING ERRCODE='42501'; END IF;
 SELECT id INTO per FROM public.periodos WHERE id=h.periodo_id AND grupo_id=u.grupo_id AND estado='abierto' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Period denied' USING ERRCODE='42501'; END IF;
 IF jsonb_array_length(p_archivos)<>2 OR
 (SELECT count(DISTINCT x->>'origen') FROM jsonb_array_elements(p_archivos) x)<>2
 THEN RAISE EXCEPTION 'Two source files required' USING ERRCODE='22023'; END IF;
 INSERT INTO public.conciliaciones(id,usuario_id,contraparte_id,cuenta_proveedor_id,periodo_id,periodo_label,estado,resumen,
 saldo_inicial_compania_ars,saldo_inicial_compania_usd,saldo_inicial_contraparte_ars,saldo_inicial_contraparte_usd,
 saldo_final_compania_ars,saldo_final_compania_usd,saldo_final_contraparte_ars,saldo_final_contraparte_usd,
 tc_cierre,diferencia_final_ars,ajustes_manuales,clasificacion_pendientes)
 SELECT p_id,p_actor,cp,h.cuenta_proveedor_id,per,p.label,'finalizada',h.resumen,
 h.saldo_inicial_compania_ars,h.saldo_inicial_compania_usd,h.saldo_inicial_contraparte_ars,h.saldo_inicial_contraparte_usd,
 h.saldo_final_compania_ars,h.saldo_final_compania_usd,h.saldo_final_contraparte_ars,h.saldo_final_contraparte_usd,
 h.tc_cierre,h.diferencia_final_ars,h.ajustes_manuales,h.clasificacion_pendientes FROM public.periodos p WHERE p.id=per;
 FOR item IN SELECT value FROM jsonb_array_elements(p_archivos) LOOP
 a := jsonb_populate_record(NULL::public.archivos_fuente,item);
 IF a.id IS NULL OR a.hash_sha256 IS NULL OR a.hash_sha256 !~ '^[0-9a-fA-F]{64}$' OR a.origen NOT IN ('compania','contraparte')
 OR a.filas_detectadas IS NULL OR a.filas_procesadas IS NULL OR a.filas_procesadas<0 OR a.filas_procesadas>a.filas_detectadas THEN
 RAISE EXCEPTION 'Invalid source evidence' USING ERRCODE='22023'; END IF;
 INSERT INTO public.archivos_fuente(id,conciliacion_id,usuario_id,origen,nombre_original,hash_sha256,filas_detectadas,filas_procesadas)
 VALUES(a.id,p_id,p_actor,a.origen,a.nombre_original,lower(a.hash_sha256),a.filas_detectadas,a.filas_procesadas);
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(p_movimientos) LOOP
 m := jsonb_populate_record(NULL::public.movimientos,item);
 IF m.id IS NULL OR NOT EXISTS(SELECT 1 FROM public.archivos_fuente f WHERE f.id=m.archivo_fuente_id AND f.conciliacion_id=p_id AND f.origen=m.origen)
 THEN RAISE EXCEPTION 'Invalid movement source' USING ERRCODE='22023'; END IF;
 INSERT INTO public.movimientos(id,conciliacion_id,archivo_fuente_id,fila_origen,origen,fecha,tipo_original,tipo_normalizado,comprobante_raw,clave_calculada,importe_ars,importe_usd,moneda,descripcion,estado_conciliacion)
 VALUES(m.id,p_id,m.archivo_fuente_id,m.fila_origen,m.origen,m.fecha,m.tipo_original,m.tipo_normalizado,m.comprobante_raw,m.clave_calculada,m.importe_ars,m.importe_usd,m.moneda,m.descripcion,m.estado_conciliacion);
 END LOOP;
 -- Source counts are claims from the client; reconcile them against the persisted rows.
 IF EXISTS (
  SELECT 1 FROM public.archivos_fuente f
  LEFT JOIN (SELECT archivo_fuente_id,count(*) AS cantidad FROM public.movimientos
             WHERE conciliacion_id=p_id GROUP BY archivo_fuente_id) v ON v.archivo_fuente_id=f.id
  WHERE f.conciliacion_id=p_id AND f.filas_procesadas IS DISTINCT FROM coalesce(v.cantidad,0)
 ) THEN RAISE EXCEPTION 'Source processed row count mismatch' USING ERRCODE='22023'; END IF;
 FOR item IN SELECT value FROM jsonb_array_elements(p_agrupaciones) LOOP
 g := jsonb_populate_record(NULL::public.matches_agrupados,item);
 IF g.mov_lado_1 IS NULL OR coalesce(cardinality(g.movs_lado_n),0)=0 OR
 EXISTS(SELECT 1 FROM unnest(array_append(g.movs_lado_n,g.mov_lado_1)) x WHERE x IS NULL OR x=ANY(ids) OR NOT EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=x AND v.conciliacion_id=p_id))
 OR (SELECT count(DISTINCT x) FROM unnest(array_append(g.movs_lado_n,g.mov_lado_1)) x)<>cardinality(g.movs_lado_n)+1
 THEN RAISE EXCEPTION 'Invalid or reused grouped movement' USING ERRCODE='22023'; END IF;
 -- The motor defines N_a_1 as company N versus counterparty 1, and 1_a_N as the reverse.
 IF g.tipo IS NULL OR g.tipo NOT IN ('N_a_1','1_a_N') OR
  EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=ANY(g.movs_lado_n) AND v.conciliacion_id=p_id
   AND v.origen IS DISTINCT FROM CASE WHEN g.tipo='N_a_1' THEN 'compania' ELSE 'contraparte' END)
  OR NOT EXISTS(SELECT 1 FROM public.movimientos v WHERE v.id=g.mov_lado_1 AND v.conciliacion_id=p_id
   AND v.origen=CASE WHEN g.tipo='N_a_1' THEN 'contraparte' ELSE 'compania' END)
 THEN RAISE EXCEPTION 'Invalid grouped movement origins' USING ERRCODE='22023'; END IF;
 ids:=ids||g.movs_lado_n||g.mov_lado_1;
 INSERT INTO public.matches_agrupados(conciliacion_id,tipo,movs_lado_n,mov_lado_1,total_lado_n_ars,total_lado_n_usd,importe_lado_1_ars,importe_lado_1_usd,diferencia_ars,diferencia_usd,estado,score_confianza,aceptado_por,aceptado_en)
 VALUES(p_id,g.tipo,g.movs_lado_n,g.mov_lado_1,g.total_lado_n_ars,g.total_lado_n_usd,g.importe_lado_1_ars,g.importe_lado_1_usd,g.diferencia_ars,g.diferencia_usd,'aceptado',g.score_confianza,p_actor,now());
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(p_decisiones) LOOP
 d:=jsonb_populate_record(NULL::public.motor_decisiones,item);
 IF (d.mov_compania_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.movimientos WHERE id=d.mov_compania_id AND conciliacion_id=p_id AND origen='compania'))
 OR (d.mov_contraparte_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.movimientos WHERE id=d.mov_contraparte_id AND conciliacion_id=p_id AND origen='contraparte'))
 THEN RAISE EXCEPTION 'Invalid decision movement' USING ERRCODE='22023'; END IF;
 INSERT INTO public.motor_decisiones(conciliacion_id,mov_compania_id,mov_contraparte_id,nivel_match,criterio,score_confianza,clave_compania,clave_contraparte,candidatos_evaluados,candidatos_descartados)
 VALUES(p_id,d.mov_compania_id,d.mov_contraparte_id,d.nivel_match,d.criterio,d.score_confianza,d.clave_compania,d.clave_contraparte,d.candidatos_evaluados,d.candidatos_descartados);
 END LOOP;
 INSERT INTO public.audit_log(usuario_id,grupo_id,accion,entidad,entidad_id,metadata)
 VALUES(p_actor,u.grupo_id,'conciliacion_creada','conciliaciones',p_id,jsonb_build_object('movimientos',jsonb_array_length(p_movimientos),'archivos',jsonb_array_length(p_archivos),'agrupaciones',jsonb_array_length(p_agrupaciones),'decisiones',jsonb_array_length(p_decisiones)));
 RETURN p_id;
END $save$;
REVOKE ALL ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb) TO service_role;

-- Candidate, not deployable until full schema and UI regression.
CREATE FUNCTION public.d002_evidence_hash(p_id uuid) RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $hash$
 SELECT encode(sha256(convert_to(jsonb_build_object(
 'version',1,'cabecera',to_jsonb(c),
 'movimientos',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.movimientos x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'archivos_fuente',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.archivos_fuente x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'matches_agrupados',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.matches_agrupados x WHERE x.conciliacion_id=c.id),'[]'::jsonb),
 'motor_decisiones',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.motor_decisiones x WHERE x.conciliacion_id=c.id),'[]'::jsonb)
 )::text,'UTF8')),'hex') FROM public.conciliaciones c WHERE c.id=p_id
$hash$;
REVOKE ALL ON FUNCTION public.d002_evidence_hash(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_evidence_hash(uuid) TO service_role;
CREATE FUNCTION public.d002_transicion_conciliacion(p_id uuid,p_actor uuid,p_accion text,p_observacion text)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE r public.conciliaciones%ROWTYPE; u public.usuarios%ROWTYPE; g uuid; h text; ts timestamptz := clock_timestamp();
BEGIN
 SELECT * INTO u FROM public.usuarios WHERE id=p_actor AND activo IS TRUE AND primer_login IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Inactive actor' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM public.conciliaciones WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unknown reconciliation' USING ERRCODE='42501'; END IF;
 SELECT grupo_id INTO g FROM public.contrapartes WHERE id=r.contraparte_id FOR SHARE;
 IF g IS NULL OR g IS DISTINCT FROM u.grupo_id THEN RAISE EXCEPTION 'Scope denied' USING ERRCODE='42501'; END IF;
 IF p_accion='cerrado_operativo' AND r.estado IN ('finalizada','reabierto') AND u.rol IN ('operativo','supervisor','admin') THEN
 UPDATE public.conciliaciones SET estado=p_accion,cerrado_por=p_actor,cerrado_fecha=ts,observacion_cierre=p_observacion WHERE id=p_id;
 ELSIF p_accion='aprobado' AND r.estado='cerrado_operativo' AND u.rol IN ('supervisor','admin') AND r.usuario_id IS NOT NULL AND r.cerrado_por IS NOT NULL AND p_actor<>r.usuario_id AND p_actor<>r.cerrado_por THEN
 UPDATE public.conciliaciones SET estado=p_accion,aprobado_por=p_actor::text,aprobado_fecha=ts::date,observacion_aprobacion=p_observacion WHERE id=p_id;
 ELSIF p_accion='reabierto' AND r.estado IN ('aprobado','cerrado_operativo') AND u.rol IN ('supervisor','admin') AND length(btrim(coalesce(p_observacion,'')))>0 THEN
 UPDATE public.conciliaciones SET estado=p_accion,reabierto_por=p_actor,reabierto_fecha=ts,aprobado_por=NULL,aprobado_fecha=NULL,cerrado_por=NULL,cerrado_fecha=NULL WHERE id=p_id;
 ELSE
 RAISE EXCEPTION 'Transition denied' USING ERRCODE='42501';
 END IF;
 SELECT public.d002_evidence_hash(p_id) INTO h;
 IF p_accion <> 'reabierto' THEN
 INSERT INTO public.firmas_conciliacion(conciliacion_id,usuario_id,tipo_firma,hash_contenido,firmado_en,password_verified)
 VALUES(p_id,p_actor,CASE WHEN p_accion='aprobado' THEN 'aprobacion_supervisor' ELSE 'cierre_operativo' END,h,ts,true);
 END IF;
 INSERT INTO public.conciliacion_historial(conciliacion_id,usuario_id,estado_anterior,estado_nuevo,accion,observacion,created_at)
 VALUES(p_id,p_actor,r.estado,p_accion,p_accion,p_observacion,ts);
 INSERT INTO public.audit_log(usuario_id,grupo_id,accion,entidad,entidad_id,metadata,created_at)
 VALUES(p_actor,g,'conciliacion_estado','conciliaciones',p_id,jsonb_build_object('anterior',r.estado,'nuevo',p_accion),ts);
END $$;
REVOKE ALL ON FUNCTION public.d002_transicion_conciliacion(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_transicion_conciliacion(uuid,uuid,text,text) TO service_role;

-- Candidate only. No production execution.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.conciliaciones,public.movimientos,public.archivos_fuente,public.matches_agrupados,public.motor_decisiones,public.firmas_conciliacion,public.conciliacion_historial FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.d002_completar_primer_login(p_actor uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 UPDATE public.usuarios SET primer_login=false,updated_at=now() WHERE id=p_actor AND activo IS TRUE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.d002_completar_primer_login(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.d002_completar_primer_login(uuid) TO service_role;
CREATE OR REPLACE FUNCTION public.escalar_reclamos_vencidos() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_count integer; v_group uuid;
BEGIN
 SELECT grupo_id INTO v_group FROM public.usuarios WHERE id=auth.uid() AND activo IS TRUE AND primer_login IS FALSE AND rol IN ('admin','supervisor');
 IF v_group IS NULL THEN RAISE EXCEPTION 'Actor denied' USING ERRCODE='42501'; END IF;
 UPDATE public.reclamos SET escalado=true,escalado_fecha=now(),escalado_por=auth.uid(),
 prioridad=CASE prioridad WHEN 'baja' THEN 'normal' WHEN 'normal' THEN 'alta' ELSE 'critica' END,updated_at=now()
 WHERE grupo_id=v_group AND estado IN ('abierto','en_seguimiento') AND fecha_limite<CURRENT_DATE AND escalado=false;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 RETURN v_count;
END $$;
REVOKE ALL ON FUNCTION public.escalar_reclamos_vencidos() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.escalar_reclamos_vencidos() TO authenticated;

DO $check$ BEGIN
 IF EXISTS(SELECT 1 FROM baseline_evidence b FULL JOIN public.conciliaciones c USING(id) WHERE b.payload IS DISTINCT FROM to_jsonb(c)) THEN RAISE EXCEPTION 'Historical header changed'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','INSERT') THEN RAISE EXCEPTION 'Direct write still enabled'; END IF;
 IF NOT has_function_privilege('service_role','public.d002_completar_primer_login(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Service grant missing'; END IF;
END $check$;

COMMIT;
SET ROLE service_role;
DO $test$
DECLARE p uuid:='70000000-0000-0000-0000-000000000001'; actor uuid:='10000000-0000-0000-0000-000000000001';
 h jsonb:='{"contraparte_id":"30000000-0000-0000-0000-000000000001","cuenta_proveedor_id":"50000000-0000-0000-0000-000000000001","periodo_id":"60000000-0000-0000-0000-000000000001","estado":"aprobado","saldo_final_compania_ars":250,"saldo_final_contraparte_ars":250,"diferencia_final_ars":0,"resumen":{"test":true}}';
 a jsonb; m jsonb; g jsonb; d jsonb;
BEGIN
 a:=jsonb_build_array(jsonb_build_object('id','80000000-0000-0000-0000-000000000001','origen','compania','nombre_original','synthetic-a.xlsx','hash_sha256',repeat('a',64),'filas_detectadas',3,'filas_procesadas',3),
 jsonb_build_object('id','80000000-0000-0000-0000-000000000002','origen','contraparte','nombre_original','synthetic-b.xlsx','hash_sha256',repeat('b',64),'filas_detectadas',2,'filas_procesadas',2));
 m:='[
 {"id":"90000000-0000-0000-0000-000000000001","archivo_fuente_id":"80000000-0000-0000-0000-000000000001","origen":"compania","fecha":"2026-12-10","importe_ars":40,"estado_conciliacion":"conciliado"},
 {"id":"90000000-0000-0000-0000-000000000002","archivo_fuente_id":"80000000-0000-0000-0000-000000000001","origen":"compania","fecha":"2026-12-10","importe_ars":60,"estado_conciliacion":"conciliado"},
 {"id":"90000000-0000-0000-0000-000000000003","archivo_fuente_id":"80000000-0000-0000-0000-000000000001","origen":"compania","fecha":"2026-12-10","importe_ars":150,"estado_conciliacion":"conciliado_dif_ars"},
 {"id":"90000000-0000-0000-0000-000000000004","archivo_fuente_id":"80000000-0000-0000-0000-000000000002","origen":"contraparte","fecha":"2026-12-10","importe_ars":100,"estado_conciliacion":"conciliado"},
 {"id":"90000000-0000-0000-0000-000000000005","archivo_fuente_id":"80000000-0000-0000-0000-000000000002","origen":"contraparte","fecha":"2026-12-10","importe_ars":150,"estado_conciliacion":"conciliado_dif_ars"}
 ]';
 g:='[{"tipo":"N_a_1","movs_lado_n":["90000000-0000-0000-0000-000000000001","90000000-0000-0000-0000-000000000002"],"mov_lado_1":"90000000-0000-0000-0000-000000000004","total_lado_n_ars":100,"importe_lado_1_ars":100,"diferencia_ars":0}]';
 d:='[{"nivel_match":1,"criterio":"fixture","mov_compania_id":"90000000-0000-0000-0000-000000000003","mov_contraparte_id":"90000000-0000-0000-0000-000000000005","score_confianza":90}]';
 BEGIN PERFORM public.d002_guardar_conciliacion(p,'10000000-0000-0000-0000-000000000003',h,a,m,g,d);
 RAISE EXCEPTION 'Cross-group save allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.d002_guardar_conciliacion(p,'10000000-0000-0000-0000-000000000004',h,a,m,g,d);
 RAISE EXCEPTION 'First-login save allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF EXISTS(SELECT 1 FROM conciliaciones WHERE id=p) THEN RAISE EXCEPTION 'Unauthorized save left rows'; END IF;
 IF public.d002_guardar_conciliacion(p,actor,h,a,m,g,d) IS DISTINCT FROM p THEN RAISE EXCEPTION 'Save response mismatch'; END IF;
 IF NOT EXISTS(SELECT 1 FROM conciliaciones WHERE id=p AND estado='finalizada' AND usuario_id=actor AND saldo_final_compania_ars=250 AND periodo_label='Diciembre 2026')
 OR (SELECT count(*) FROM archivos_fuente WHERE conciliacion_id=p)<>2 OR (SELECT count(*) FROM movimientos WHERE conciliacion_id=p)<>5
 OR (SELECT count(*) FROM matches_agrupados WHERE conciliacion_id=p AND estado='aceptado')<>1
 OR (SELECT count(*) FROM motor_decisiones WHERE conciliacion_id=p AND mov_compania_id IS NOT NULL AND mov_contraparte_id IS NOT NULL)<>1
 OR (SELECT count(*) FROM audit_log WHERE entidad_id=p)<>1 THEN RAISE EXCEPTION 'Incomplete full-shape save'; END IF;
 IF NOT EXISTS(SELECT 1 FROM contrapartes c JOIN conciliaciones x ON x.contraparte_id=c.id WHERE x.id=p AND c.prox_conciliacion=(x.created_at+interval '1 month')::date AND c.prox_alerta=(x.created_at+interval '7 days')::date)
 THEN RAISE EXCEPTION 'Existing calendar trigger behavior not preserved'; END IF;
 BEGIN PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000003','cerrado_operativo','cross');
 RAISE EXCEPTION 'Cross-group transition allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000004','cerrado_operativo','first login');
 RAISE EXCEPTION 'First-login transition allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000005','cerrado_operativo','inactive');
 RAISE EXCEPTION 'Inactive transition allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.d002_transicion_conciliacion(p,actor,'cerrado_operativo','close');
 BEGIN PERFORM public.d002_transicion_conciliacion(p,actor,'aprobado','self');
 RAISE EXCEPTION 'Self approval allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000002','aprobado','approve');
 IF NOT EXISTS(SELECT 1 FROM firmas_conciliacion WHERE conciliacion_id=p AND tipo_firma='aprobacion_supervisor' AND hash_contenido=public.d002_evidence_hash(p)) THEN RAISE EXCEPTION 'Approval digest mismatch'; END IF;
END $test$;
RESET ROLE;
CREATE TEMP TABLE before_compensation AS
SELECT 'conciliaciones' AS t,id,to_jsonb(x) AS payload FROM conciliaciones x
UNION ALL SELECT 'movimientos',id,to_jsonb(x) FROM movimientos x
UNION ALL SELECT 'archivos_fuente',id,to_jsonb(x) FROM archivos_fuente x
UNION ALL SELECT 'matches_agrupados',id,to_jsonb(x) FROM matches_agrupados x
UNION ALL SELECT 'motor_decisiones',id,to_jsonb(x) FROM motor_decisiones x
UNION ALL SELECT 'firmas_conciliacion',id,to_jsonb(x) FROM firmas_conciliacion x
UNION ALL SELECT 'conciliacion_historial',id,to_jsonb(x) FROM conciliacion_historial x
UNION ALL SELECT 'audit_log',id,to_jsonb(x) FROM audit_log x;
-- Safe containment, not a return to insecure legacy grants. Maintain read-only access
-- and retain hash verification, guards and all evidence while writes are frozen.
BEGIN;
REVOKE EXECUTE ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb),public.d002_transicion_conciliacion(uuid,uuid,text,text),public.d002_completar_primer_login(uuid) FROM service_role;
COMMIT;
DO $check$ BEGIN
 IF has_function_privilege('service_role','public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb)','EXECUTE') OR has_function_privilege('service_role','public.d002_transicion_conciliacion(uuid,uuid,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Write freeze failed'; END IF;
 IF has_table_privilege('authenticated','public.conciliaciones','INSERT') THEN RAISE EXCEPTION 'Insecure legacy grants restored'; END IF;
 IF EXISTS(
 WITH after_rows AS (
 SELECT 'conciliaciones' AS t,id,to_jsonb(x) AS payload FROM conciliaciones x
 UNION ALL SELECT 'movimientos',id,to_jsonb(x) FROM movimientos x
 UNION ALL SELECT 'archivos_fuente',id,to_jsonb(x) FROM archivos_fuente x
 UNION ALL SELECT 'matches_agrupados',id,to_jsonb(x) FROM matches_agrupados x
 UNION ALL SELECT 'motor_decisiones',id,to_jsonb(x) FROM motor_decisiones x
 UNION ALL SELECT 'firmas_conciliacion',id,to_jsonb(x) FROM firmas_conciliacion x
 UNION ALL SELECT 'conciliacion_historial',id,to_jsonb(x) FROM conciliacion_historial x
 UNION ALL SELECT 'audit_log',id,to_jsonb(x) FROM audit_log x)
 SELECT 1 FROM before_compensation b FULL JOIN after_rows a USING(t,id) WHERE b.payload IS DISTINCT FROM a.payload
 ) THEN RAISE EXCEPTION 'Evidence changed after containment'; END IF;
END $check$;
BEGIN;
GRANT EXECUTE ON FUNCTION public.d002_guardar_conciliacion(uuid,uuid,jsonb,jsonb,jsonb,jsonb,jsonb),public.d002_transicion_conciliacion(uuid,uuid,text,text),public.d002_completar_primer_login(uuid) TO service_role;
COMMIT;
SET ROLE service_role;
DO $check$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM firmas_conciliacion WHERE conciliacion_id='70000000-0000-0000-0000-000000000001' AND tipo_firma='aprobacion_supervisor' AND hash_contenido=public.d002_evidence_hash(conciliacion_id)) THEN RAISE EXCEPTION 'Post-containment evidence digest mismatch'; END IF;
END $check$;
RESET ROLE;
SELECT 'Postcommit containment and recovery preserved historical and new evidence' AS result;
