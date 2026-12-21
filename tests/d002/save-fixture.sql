-- Synthetic schema matching columns consumed by save candidate; no production data.
CREATE TABLE usuarios(id uuid PRIMARY KEY,grupo_id uuid NOT NULL,activo boolean,primer_login boolean,rol text);
CREATE TABLE contrapartes(id uuid PRIMARY KEY,grupo_id uuid,activo boolean);
CREATE TABLE sociedades(id uuid PRIMARY KEY,grupo_id uuid);
CREATE TABLE cuentas_proveedor(id uuid PRIMARY KEY,contraparte_id uuid REFERENCES contrapartes, sociedad_id uuid REFERENCES sociedades,activo boolean);
CREATE TABLE periodos(id uuid PRIMARY KEY,grupo_id uuid,estado text,label text);
CREATE TABLE conciliaciones(id uuid PRIMARY KEY,usuario_id uuid REFERENCES usuarios,contraparte_id uuid REFERENCES contrapartes,cuenta_proveedor_id uuid REFERENCES cuentas_proveedor,periodo_id uuid REFERENCES periodos,periodo_label text,estado text,resumen jsonb,
saldo_inicial_compania_ars numeric,saldo_inicial_compania_usd numeric,saldo_inicial_contraparte_ars numeric,saldo_inicial_contraparte_usd numeric,
saldo_final_compania_ars numeric,saldo_final_compania_usd numeric,saldo_final_contraparte_ars numeric,saldo_final_contraparte_usd numeric,tc_cierre numeric,diferencia_final_ars numeric,ajustes_manuales jsonb,clasificacion_pendientes jsonb);
CREATE TABLE archivos_fuente(id uuid PRIMARY KEY,conciliacion_id uuid REFERENCES conciliaciones,usuario_id uuid REFERENCES usuarios,origen text CHECK(origen IN ('compania','contraparte')),nombre_original text NOT NULL,hash_sha256 text NOT NULL,filas_detectadas int,filas_procesadas int);
CREATE TABLE movimientos(id uuid PRIMARY KEY,conciliacion_id uuid REFERENCES conciliaciones,archivo_fuente_id uuid REFERENCES archivos_fuente,fila_origen int,origen text CHECK(origen IN ('compania','contraparte')),fecha date,tipo_original text,tipo_normalizado text,comprobante_raw text,clave_calculada text,importe_ars numeric,importe_usd numeric,moneda text,descripcion text,estado_conciliacion text CHECK(estado_conciliacion IN ('pendiente','conciliado')));
CREATE TABLE matches_agrupados(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),conciliacion_id uuid REFERENCES conciliaciones,tipo text CHECK(tipo IN ('N_a_1','1_a_N')),movs_lado_n uuid[] NOT NULL,mov_lado_1 uuid REFERENCES movimientos,total_lado_n_ars numeric,total_lado_n_usd numeric,importe_lado_1_ars numeric,importe_lado_1_usd numeric,diferencia_ars numeric,diferencia_usd numeric,estado text,score_confianza numeric,aceptado_por uuid REFERENCES usuarios,aceptado_en timestamptz);
CREATE TABLE motor_decisiones(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),conciliacion_id uuid REFERENCES conciliaciones,mov_compania_id uuid REFERENCES movimientos,mov_contraparte_id uuid REFERENCES movimientos,nivel_match int NOT NULL,criterio text NOT NULL,score_confianza numeric,clave_compania text,clave_contraparte text,candidatos_evaluados int,candidatos_descartados jsonb);
CREATE TABLE audit_log(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),usuario_id uuid REFERENCES usuarios,grupo_id uuid,accion text,entidad text,entidad_id uuid,metadata jsonb CHECK(metadata->>'decisiones'<>'502'));
INSERT INTO usuarios VALUES('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',true,false,'operativo'),('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002',true,false,'operativo');
INSERT INTO contrapartes VALUES('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',true);
INSERT INTO sociedades VALUES('40000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001');
INSERT INTO cuentas_proveedor VALUES('50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001',true);
INSERT INTO periodos VALUES('60000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','abierto','Diciembre 2026');
GRANT SELECT,INSERT,UPDATE ON ALL TABLES IN SCHEMA public TO service_role;
\ir save-candidate.sql
SET ROLE service_role;
DO $test$
DECLARE id uuid:='70000000-0000-0000-0000-000000000001'; actor uuid:='10000000-0000-0000-0000-000000000001';
 h jsonb:='{"contraparte_id":"30000000-0000-0000-0000-000000000001","cuenta_proveedor_id":"50000000-0000-0000-0000-000000000001","periodo_id":"60000000-0000-0000-0000-000000000001","estado":"aprobado"}';
 a jsonb; m jsonb; g jsonb; d jsonb;
BEGIN
 a:=jsonb_build_array(jsonb_build_object('id','80000000-0000-0000-0000-000000000001','origen','compania','nombre_original','a.xlsx','hash_sha256',repeat('a',64),'filas_detectadas',1,'filas_procesadas',1),jsonb_build_object('id','80000000-0000-0000-0000-000000000002','origen','contraparte','nombre_original','b.xlsx','hash_sha256',repeat('b',64),'filas_detectadas',1,'filas_procesadas',1));
 m:='[{"id":"90000000-0000-0000-0000-000000000001","archivo_fuente_id":"80000000-0000-0000-0000-000000000001","origen":"compania","estado_conciliacion":"pendiente"},{"id":"90000000-0000-0000-0000-000000000002","archivo_fuente_id":"80000000-0000-0000-0000-000000000002","origen":"contraparte","estado_conciliacion":"pendiente"}]';
 g:='[{"tipo":"N_a_1","movs_lado_n":["90000000-0000-0000-0000-000000000001"],"mov_lado_1":"90000000-0000-0000-0000-000000000002"}]';
 SELECT jsonb_agg(jsonb_build_object('nivel_match',1,'criterio','synthetic')) INTO d FROM generate_series(1,501);
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,'10000000-0000-0000-0000-000000000002',h,a,m,g,d);
 RAISE EXCEPTION 'Cross-group accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,g||g,d);
 RAISE EXCEPTION 'Reused grouping accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- A file may report more detected rows than processed, but cannot misstate the stored count.
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,jsonb_set(jsonb_set(a,'{0,filas_detectadas}','2'),'{0,filas_procesadas}','2'),m,g,d);
 RAISE EXCEPTION 'Overstated processed count accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,jsonb_set(a,'{0,filas_procesadas}','0'),m,g,d);
 RAISE EXCEPTION 'Understated processed count accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,jsonb_set(g,'{0,tipo}','"1_a_N"'),d);
 RAISE EXCEPTION 'Reversed group sides accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,jsonb_set(g,'{0,tipo}','null'),d);
 RAISE EXCEPTION 'Null grouping type accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- Two company movements, no counterpart movement: valid source counts but invalid group.
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,
   jsonb_set(jsonb_set(jsonb_set(a,'{0,filas_detectadas}','2'),'{0,filas_procesadas}','2'),'{1,filas_procesadas}','0'),
   jsonb_set(jsonb_set(m,'{1,archivo_fuente_id}','"80000000-0000-0000-0000-000000000001"'),'{1,origen}','"compania"'),g,d);
 RAISE EXCEPTION 'Same-side grouping accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,g,d||'[{"nivel_match":1,"criterio":"audit failure"}]'::jsonb);
 RAISE EXCEPTION 'Audit failure not injected'; EXCEPTION WHEN check_violation THEN NULL; END;
 IF EXISTS(SELECT 1 FROM conciliaciones) OR EXISTS(SELECT 1 FROM archivos_fuente) OR EXISTS(SELECT 1 FROM movimientos) OR EXISTS(SELECT 1 FROM matches_agrupados) OR EXISTS(SELECT 1 FROM motor_decisiones) OR EXISTS(SELECT 1 FROM audit_log) THEN RAISE EXCEPTION 'Partial save'; END IF;
 -- Verify the inverse orientation also succeeds; deliberately roll this trial back.
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,
  '[{"tipo":"1_a_N","movs_lado_n":["90000000-0000-0000-0000-000000000002"],"mov_lado_1":"90000000-0000-0000-0000-000000000001"}]'::jsonb,d);
 IF NOT EXISTS(SELECT 1 FROM matches_agrupados WHERE tipo='1_a_N') THEN RAISE EXCEPTION 'Inverse grouping missing'; END IF;
 RAISE SQLSTATE 'ZX001' USING MESSAGE='Rollback successful inverse trial';
 EXCEPTION WHEN SQLSTATE 'ZX001' THEN NULL; END;
 -- Extra detected but unprocessed lines remain allowed (e.g. headings), with actual counts preserved.
 PERFORM public.d002_guardar_conciliacion(id,actor,h,jsonb_set(a,'{0,filas_detectadas}','2'),m,g,d);
 IF (SELECT filas_detectadas FROM archivos_fuente WHERE origen='compania')<>2 OR (SELECT filas_procesadas FROM archivos_fuente WHERE origen='compania')<>1 THEN RAISE EXCEPTION 'Source counters not preserved'; END IF;
 IF (SELECT estado FROM conciliaciones)<>'finalizada' OR (SELECT count(*) FROM archivos_fuente)<>2 OR (SELECT count(*) FROM movimientos)<>2 OR (SELECT count(*) FROM matches_agrupados)<>1 OR (SELECT count(*) FROM motor_decisiones)<>501 OR (SELECT count(*) FROM audit_log)<>1 THEN RAISE EXCEPTION 'Incomplete save'; END IF;
 BEGIN
 PERFORM public.d002_guardar_conciliacion(id,actor,h,a,m,g,d);
 RAISE EXCEPTION 'Duplicate accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
END $test$;
RESET ROLE;
SELECT 'save candidate regression passed; source counts and grouped origins verified' AS result;
