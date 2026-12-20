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
\ir real-schema-guard.sql
\ir save-candidate.sql
\ir transition-candidate.sql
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
 IF EXISTS(SELECT 1 FROM conciliaciones) THEN RAISE EXCEPTION 'Unauthorized save left rows'; END IF;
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
SET ROLE authenticated;
DO $$ BEGIN
 BEGIN UPDATE movimientos SET importe_ars=999; RAISE EXCEPTION 'Approved evidence editable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE conciliaciones SET estado='reabierto'; RAISE EXCEPTION 'Direct reopening allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM firmas_conciliacion; RAISE EXCEPTION 'Signature deletion allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET ROLE service_role;
DO $test$
DECLARE p uuid:='70000000-0000-0000-0000-000000000001'; old_hash text;
BEGIN
 SELECT hash_contenido INTO old_hash FROM firmas_conciliacion WHERE conciliacion_id=p AND tipo_firma='aprobacion_supervisor';
 PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000002','reabierto','synthetic correction');
 BEGIN UPDATE movimientos SET match_id='90000000-0000-0000-0000-000000000002' WHERE id='90000000-0000-0000-0000-000000000001';
 RAISE EXCEPTION 'Same-side match accepted' USING ERRCODE='ZX001'; EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'Invalid match scope' THEN RAISE; END IF; END;
 UPDATE movimientos SET match_id='90000000-0000-0000-0000-000000000005' WHERE id='90000000-0000-0000-0000-000000000003';
 UPDATE movimientos SET descripcion='corrected' WHERE id='90000000-0000-0000-0000-000000000001';
 PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000001','cerrado_operativo','second close');
 PERFORM public.d002_transicion_conciliacion(p,'10000000-0000-0000-0000-000000000002','aprobado','second approve');
 IF (SELECT count(*) FROM firmas_conciliacion WHERE conciliacion_id=p)<>4
 OR (SELECT count(*) FROM conciliacion_historial WHERE conciliacion_id=p)<>5
 OR (SELECT count(*) FROM audit_log WHERE entidad_id=p)<>6
 OR (SELECT count(*) FROM movimientos WHERE conciliacion_id=p)<>5
 OR NOT EXISTS(SELECT 1 FROM firmas_conciliacion WHERE conciliacion_id=p AND hash_contenido=old_hash)
 OR public.d002_evidence_hash(p)=old_hash
 OR NOT EXISTS(SELECT 1 FROM firmas_conciliacion WHERE conciliacion_id=p AND tipo_firma='aprobacion_supervisor' AND hash_contenido=public.d002_evidence_hash(p))
 THEN RAISE EXCEPTION 'Integrated second cycle failed'; END IF;
END $test$;
RESET ROLE;
SELECT 'Integrated schema-shape save, authorization, calendar, approval, reopening and evidence checks passed' AS result;
