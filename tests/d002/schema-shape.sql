-- Synthetic CI fixture: 13 application tables, column types, nullability, defaults and constraints
-- checked against read-only catalog metadata on 2026-12-19. No production rows, secrets,
-- real users, grants or RLS policy dump. External reference tables are PK-only stubs.
-- This is not a migration and cannot run against the live database.
\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'd002_schema_integration' THEN RAISE EXCEPTION 'Not the disposable fixture database'; END IF; END $$;
CREATE SCHEMA auth;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE TABLE public.grupos_trabajo(id uuid PRIMARY KEY);
CREATE TABLE public.empresas(id uuid PRIMARY KEY);
CREATE TABLE public.tipos_cambio(id uuid PRIMARY KEY);
CREATE TABLE public.archivos_fuente (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid,
 usuario_id uuid,
 origen text NOT NULL,
 nombre_original text NOT NULL,
 hash_sha256 text NOT NULL,
 filas_detectadas integer,
 filas_procesadas integer,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.audit_log (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 usuario_id uuid,
 grupo_id uuid,
 accion text NOT NULL,
 entidad text,
 entidad_id uuid,
 metadata jsonb,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.conciliacion_historial (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid NOT NULL,
 usuario_id uuid,
 estado_anterior text,
 estado_nuevo text NOT NULL,
 accion text NOT NULL,
 observacion text,
 metadata jsonb,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.conciliaciones (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 contraparte_id uuid,
 periodo_desde date,
 periodo_hasta date,
 saldo_inicial_ars numeric(20,2) DEFAULT 0,
 saldo_inicial_usd numeric(20,2) DEFAULT 0,
 saldo_final_compania_ars numeric(20,2),
 saldo_final_contraparte_ars numeric(20,2),
 diferencia_final_ars numeric(20,2),
 estado text DEFAULT 'borrador'::text,
 resumen jsonb,
 created_at timestamp with time zone DEFAULT now(),
 updated_at timestamp with time zone DEFAULT now(),
 saldo_inicial_compania_ars numeric(20,2) DEFAULT 0,
 saldo_inicial_compania_usd numeric(20,2) DEFAULT 0,
 saldo_inicial_contraparte_ars numeric(20,2) DEFAULT 0,
 saldo_inicial_contraparte_usd numeric(20,2) DEFAULT 0,
 saldo_final_compania_usd numeric(20,2),
 saldo_final_contraparte_usd numeric(20,2),
 tc_cierre numeric(20,4),
 ajustes_manuales jsonb DEFAULT '[]'::jsonb,
 clasificacion_pendientes jsonb DEFAULT '{}'::jsonb,
 firmado_por text,
 firmado_fecha date,
 aprobado_por text,
 aprobado_fecha date,
 periodo_label text,
 usuario_id uuid,
 tipo_cambio_id uuid,
 diferencia_usd numeric(20,2),
 saldo_final_compania_usd_calc numeric(20,2),
 saldo_final_contraparte_usd_calc numeric(20,2),
 cuenta_proveedor_id uuid,
 cerrado_por uuid,
 cerrado_fecha timestamp with time zone,
 reabierto_por uuid,
 reabierto_fecha timestamp with time zone,
 observacion_cierre text,
 observacion_aprobacion text,
 periodo_id uuid
);
CREATE TABLE public.contrapartes (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 empresa_id uuid,
 nombre text NOT NULL,
 cuit text,
 tipo text DEFAULT 'proveedor'::text,
 created_at timestamp with time zone DEFAULT now(),
 grupo_id uuid,
 cuenta_interna text,
 es_contraparte boolean DEFAULT false NOT NULL,
 rubro text,
 grupo_economico text,
 sociedad text,
 categoria text DEFAULT 'B'::text,
 prox_conciliacion date,
 conciliador_id uuid,
 activo boolean DEFAULT true NOT NULL,
 email_contacto text,
 telefono text,
 observaciones text,
 updated_at timestamp with time zone DEFAULT now(),
 prox_alerta date,
 sociedad_id uuid
);
CREATE TABLE public.cuentas_proveedor (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 contraparte_id uuid NOT NULL,
 sociedad_id uuid NOT NULL,
 cuenta_interna text NOT NULL,
 descripcion text,
 activo boolean DEFAULT true NOT NULL,
 created_at timestamp with time zone DEFAULT now(),
 updated_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.firmas_conciliacion (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid NOT NULL,
 usuario_id uuid NOT NULL,
 tipo_firma text NOT NULL,
 hash_contenido text NOT NULL,
 ip_origen text,
 user_agent text,
 firmado_en timestamp with time zone DEFAULT now() NOT NULL,
 password_verified boolean DEFAULT false NOT NULL,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.matches_agrupados (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid NOT NULL,
 tipo text NOT NULL,
 movs_lado_n uuid[] NOT NULL,
 mov_lado_1 uuid NOT NULL,
 total_lado_n_ars numeric(18,2),
 total_lado_n_usd numeric(18,2),
 importe_lado_1_ars numeric(18,2),
 importe_lado_1_usd numeric(18,2),
 diferencia_ars numeric(18,2),
 diferencia_usd numeric(18,2),
 estado text DEFAULT 'sugerido'::text NOT NULL,
 score_confianza numeric(5,2),
 creado_por_motor boolean DEFAULT true,
 aceptado_por uuid,
 aceptado_en timestamp with time zone,
 rechazado_por uuid,
 rechazado_en timestamp with time zone,
 observacion text,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.motor_decisiones (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid NOT NULL,
 mov_compania_id uuid,
 mov_contraparte_id uuid,
 nivel_match integer NOT NULL,
 criterio text NOT NULL,
 score_confianza numeric(5,2),
 clave_compania text,
 clave_contraparte text,
 candidatos_evaluados integer DEFAULT 0,
 candidatos_descartados jsonb,
 created_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.movimientos (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 conciliacion_id uuid,
 origen text NOT NULL,
 fecha date,
 tipo_original text,
 tipo_normalizado text,
 comprobante_raw text,
 clave_calculada text,
 importe_ars numeric(20,2),
 importe_usd numeric(20,2),
 moneda text,
 descripcion text,
 estado_conciliacion text,
 match_id uuid,
 created_at timestamp with time zone DEFAULT now(),
 archivo_fuente_id uuid,
 fila_origen integer
);
CREATE TABLE public.periodos (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 grupo_id uuid NOT NULL,
 label text NOT NULL,
 anio integer NOT NULL,
 mes integer NOT NULL,
 fecha_inicio date NOT NULL,
 fecha_fin date NOT NULL,
 estado text DEFAULT 'abierto'::text NOT NULL,
 created_at timestamp with time zone DEFAULT now(),
 updated_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.sociedades (
 id uuid DEFAULT gen_random_uuid() NOT NULL,
 grupo_id uuid NOT NULL,
 nombre text NOT NULL,
 codigo text,
 activo boolean DEFAULT true NOT NULL,
 created_at timestamp with time zone DEFAULT now(),
 updated_at timestamp with time zone DEFAULT now()
);
CREATE TABLE public.usuarios (
 id uuid NOT NULL,
 grupo_id uuid NOT NULL,
 nombre text NOT NULL,
 email text NOT NULL,
 rol text DEFAULT 'operativo'::text NOT NULL,
 primer_login boolean DEFAULT true NOT NULL,
 activo boolean DEFAULT true NOT NULL,
 created_by uuid,
 created_at timestamp with time zone DEFAULT now(),
 updated_at timestamp with time zone DEFAULT now(),
 ultimo_acceso timestamp with time zone
);
ALTER TABLE public.archivos_fuente ADD CONSTRAINT archivos_fuente_origen_check CHECK (origen = ANY (ARRAY['compania'::text, 'contraparte'::text]));
ALTER TABLE public.archivos_fuente ADD CONSTRAINT archivos_fuente_pkey PRIMARY KEY (id);
ALTER TABLE public.audit_log ADD CONSTRAINT audit_log_pkey PRIMARY KEY (id);
ALTER TABLE public.conciliacion_historial ADD CONSTRAINT conciliacion_historial_pkey PRIMARY KEY (id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_estado_check CHECK (estado = ANY (ARRAY['borrador'::text, 'en_proceso'::text, 'finalizada'::text, 'cerrado_operativo'::text, 'aprobado'::text, 'reabierto'::text]));
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_pkey PRIMARY KEY (id);
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_categoria_check CHECK (categoria = ANY (ARRAY['A'::text, 'B'::text, 'C'::text, 'D'::text, 'E'::text, 'F'::text]));
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_tipo_check CHECK (tipo = ANY (ARRAY['proveedor'::text, 'cliente'::text, 'ambos'::text]));
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_pkey PRIMARY KEY (id);
ALTER TABLE public.cuentas_proveedor ADD CONSTRAINT cuentas_proveedor_pkey PRIMARY KEY (id);
ALTER TABLE public.cuentas_proveedor ADD CONSTRAINT cuentas_proveedor_contraparte_id_sociedad_id_cuenta_interna_key UNIQUE (contraparte_id, sociedad_id, cuenta_interna);
ALTER TABLE public.firmas_conciliacion ADD CONSTRAINT firmas_conciliacion_tipo_firma_check CHECK (tipo_firma = ANY (ARRAY['cierre_operativo'::text, 'aprobacion_supervisor'::text]));
ALTER TABLE public.firmas_conciliacion ADD CONSTRAINT firmas_conciliacion_pkey PRIMARY KEY (id);
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_estado_check CHECK (estado = ANY (ARRAY['sugerido'::text, 'aceptado'::text, 'rechazado'::text]));
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_tipo_check CHECK (tipo = ANY (ARRAY['N_a_1'::text, '1_a_N'::text]));
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_pkey PRIMARY KEY (id);
ALTER TABLE public.motor_decisiones ADD CONSTRAINT motor_decisiones_pkey PRIMARY KEY (id);
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_estado_conciliacion_check CHECK (estado_conciliacion = ANY (ARRAY['conciliado'::text, 'conciliado_dif_ars'::text, 'conciliado_dif_real'::text, 'pendiente'::text, 'ajuste_propio'::text, 'tipo_no_clasificado'::text, 'posterior_msu'::text, 'pendiente_msu'::text, 'posterior_contraparte'::text, 'no_contraparte'::text, 'ajuste_msu'::text, 'arrastre'::text, 'sin_clasificar'::text, 'clasificado'::text]));
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_origen_check CHECK (origen = ANY (ARRAY['compania'::text, 'contraparte'::text]));
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_pkey PRIMARY KEY (id);
ALTER TABLE public.periodos ADD CONSTRAINT periodos_estado_check CHECK (estado = ANY (ARRAY['abierto'::text, 'cerrado'::text, 'archivado'::text]));
ALTER TABLE public.periodos ADD CONSTRAINT periodos_mes_check CHECK (mes >= 1 AND mes <= 12);
ALTER TABLE public.periodos ADD CONSTRAINT periodos_pkey PRIMARY KEY (id);
ALTER TABLE public.periodos ADD CONSTRAINT periodos_grupo_id_anio_mes_key UNIQUE (grupo_id, anio, mes);
ALTER TABLE public.sociedades ADD CONSTRAINT sociedades_pkey PRIMARY KEY (id);
ALTER TABLE public.sociedades ADD CONSTRAINT sociedades_grupo_id_nombre_key UNIQUE (grupo_id, nombre);
ALTER TABLE public.usuarios ADD CONSTRAINT usuarios_rol_check CHECK (rol = ANY (ARRAY['admin'::text, 'supervisor'::text, 'operativo'::text]));
ALTER TABLE public.usuarios ADD CONSTRAINT usuarios_pkey PRIMARY KEY (id);
ALTER TABLE public.archivos_fuente ADD CONSTRAINT archivos_fuente_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.archivos_fuente ADD CONSTRAINT archivos_fuente_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);
ALTER TABLE public.audit_log ADD CONSTRAINT audit_log_grupo_id_fkey FOREIGN KEY (grupo_id) REFERENCES public.grupos_trabajo(id);
ALTER TABLE public.audit_log ADD CONSTRAINT audit_log_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);
ALTER TABLE public.conciliacion_historial ADD CONSTRAINT conciliacion_historial_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.conciliacion_historial ADD CONSTRAINT conciliacion_historial_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_cerrado_por_fkey FOREIGN KEY (cerrado_por) REFERENCES public.usuarios(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_contraparte_id_fkey FOREIGN KEY (contraparte_id) REFERENCES public.contrapartes(id) ON DELETE CASCADE;
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_cuenta_proveedor_id_fkey FOREIGN KEY (cuenta_proveedor_id) REFERENCES public.cuentas_proveedor(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_periodo_id_fkey FOREIGN KEY (periodo_id) REFERENCES public.periodos(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_reabierto_por_fkey FOREIGN KEY (reabierto_por) REFERENCES public.usuarios(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_tipo_cambio_id_fkey FOREIGN KEY (tipo_cambio_id) REFERENCES public.tipos_cambio(id);
ALTER TABLE public.conciliaciones ADD CONSTRAINT conciliaciones_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_conciliador_id_fkey FOREIGN KEY (conciliador_id) REFERENCES public.usuarios(id);
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_empresa_id_fkey FOREIGN KEY (empresa_id) REFERENCES public.empresas(id) ON DELETE CASCADE;
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_grupo_id_fkey FOREIGN KEY (grupo_id) REFERENCES public.grupos_trabajo(id);
ALTER TABLE public.contrapartes ADD CONSTRAINT contrapartes_sociedad_id_fkey FOREIGN KEY (sociedad_id) REFERENCES public.sociedades(id);
ALTER TABLE public.cuentas_proveedor ADD CONSTRAINT cuentas_proveedor_contraparte_id_fkey FOREIGN KEY (contraparte_id) REFERENCES public.contrapartes(id) ON DELETE CASCADE;
ALTER TABLE public.cuentas_proveedor ADD CONSTRAINT cuentas_proveedor_sociedad_id_fkey FOREIGN KEY (sociedad_id) REFERENCES public.sociedades(id) ON DELETE CASCADE;
ALTER TABLE public.firmas_conciliacion ADD CONSTRAINT firmas_conciliacion_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.firmas_conciliacion ADD CONSTRAINT firmas_conciliacion_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_aceptado_por_fkey FOREIGN KEY (aceptado_por) REFERENCES public.usuarios(id);
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_mov_lado_1_fkey FOREIGN KEY (mov_lado_1) REFERENCES public.movimientos(id) ON DELETE CASCADE;
ALTER TABLE public.matches_agrupados ADD CONSTRAINT matches_agrupados_rechazado_por_fkey FOREIGN KEY (rechazado_por) REFERENCES public.usuarios(id);
ALTER TABLE public.motor_decisiones ADD CONSTRAINT motor_decisiones_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.motor_decisiones ADD CONSTRAINT motor_decisiones_mov_compania_id_fkey FOREIGN KEY (mov_compania_id) REFERENCES public.movimientos(id);
ALTER TABLE public.motor_decisiones ADD CONSTRAINT motor_decisiones_mov_contraparte_id_fkey FOREIGN KEY (mov_contraparte_id) REFERENCES public.movimientos(id);
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_archivo_fuente_id_fkey FOREIGN KEY (archivo_fuente_id) REFERENCES public.archivos_fuente(id);
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_conciliacion_id_fkey FOREIGN KEY (conciliacion_id) REFERENCES public.conciliaciones(id) ON DELETE CASCADE;
ALTER TABLE public.movimientos ADD CONSTRAINT movimientos_match_id_fkey FOREIGN KEY (match_id) REFERENCES public.movimientos(id) ON DELETE SET NULL;
ALTER TABLE public.periodos ADD CONSTRAINT periodos_grupo_id_fkey FOREIGN KEY (grupo_id) REFERENCES public.grupos_trabajo(id);
ALTER TABLE public.sociedades ADD CONSTRAINT sociedades_grupo_id_fkey FOREIGN KEY (grupo_id) REFERENCES public.grupos_trabajo(id) ON DELETE CASCADE;
ALTER TABLE public.usuarios ADD CONSTRAINT usuarios_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.usuarios(id);
ALTER TABLE public.usuarios ADD CONSTRAINT usuarios_grupo_id_fkey FOREIGN KEY (grupo_id) REFERENCES public.grupos_trabajo(id) ON DELETE CASCADE;
ALTER TABLE public.usuarios ADD CONSTRAINT usuarios_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
-- Reproduce the existing trigger behavior in the fixture, not the deployed functions.
CREATE FUNCTION public.fixture_calendar() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE cat text; BEGIN
 SELECT categoria INTO cat FROM public.contrapartes WHERE id=NEW.contraparte_id;
 UPDATE public.contrapartes SET
  prox_conciliacion=CASE WHEN cat IN ('A','B') THEN (NEW.created_at+interval '1 month')::date WHEN cat IN ('C','D') THEN (NEW.created_at+interval '12 months')::date ELSE NULL END,
  prox_alerta=CASE WHEN cat='A' THEN (NEW.created_at+interval '7 days')::date ELSE NULL END,
  updated_at=now() WHERE id=NEW.contraparte_id;
 RETURN NEW;
END $$;
CREATE TRIGGER fixture_calendar AFTER INSERT ON public.conciliaciones FOR EACH ROW EXECUTE FUNCTION public.fixture_calendar();
CREATE FUNCTION public.fixture_match_scope() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NEW.match_id IS NOT NULL AND (
  NOT EXISTS(SELECT 1 FROM public.movimientos m WHERE m.id=NEW.match_id AND m.conciliacion_id=NEW.conciliacion_id)
  OR EXISTS(SELECT 1 FROM public.movimientos m WHERE m.id=NEW.match_id AND m.origen=NEW.origen)
 ) THEN RAISE EXCEPTION 'Invalid match scope'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER fixture_match_scope BEFORE INSERT OR UPDATE OF match_id ON public.movimientos FOR EACH ROW EXECUTE FUNCTION public.fixture_match_scope();
