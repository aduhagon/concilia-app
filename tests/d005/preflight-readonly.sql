-- Read-only preflight; no changes to production.
SELECT jsonb_build_object(
 'period_columns',(SELECT jsonb_agg(column_name ORDER BY ordinal_position) FROM information_schema.columns WHERE table_schema='public' AND table_name='periodos'),
 'period_status',(SELECT jsonb_agg(jsonb_build_object('estado',estado,'count',n)) FROM (SELECT estado,count(*) n FROM public.periodos GROUP BY estado)s),
 'legacy_without_period',(SELECT count(*) FROM public.conciliaciones WHERE periodo_id IS NULL),
 'total_reconciliations',(SELECT count(*) FROM public.conciliaciones),
 'candidate_functions',(SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND (proname LIKE 'd002_%' OR proname LIKE 'd005_%')),
 'suspended_groups',(SELECT count(*) FROM public.grupos_trabajo WHERE activo IS NOT TRUE),
 'pending_invites',(SELECT count(*) FROM public.invitaciones WHERE NOT usado AND expira_at>now()),
 'period_constraints',(SELECT jsonb_agg(pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid='public.periodos'::regclass),
 'legacy_functions',(SELECT jsonb_agg(jsonb_build_object('name',proname,'args',pg_get_function_identity_arguments(p.oid),'returns',pg_get_function_result(p.oid),'owner',pg_get_userbyid(proowner))) FROM pg_proc p JOIN pg_namespace n ON p.pronamespace=n.oid WHERE n.nspname='public' AND proname IN ('cerrar_periodo','get_mi_grupo_id','get_mi_rol','set_grupo_activo','set_usuario_activo','crear_notificacion_aprobacion','crear_notificacion_reapertura','crear_notificaciones_cierre','escalar_reclamos_vencidos','es_super_admin'))
) AS d005_preflight;
