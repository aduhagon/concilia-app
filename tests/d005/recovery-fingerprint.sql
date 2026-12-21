-- Deterministic synthetic data and effective authorization fingerprint.
-- Read-only; execute only in disposable CI databases.
WITH evidence AS (
 SELECT 'conciliaciones' AS entity,count(*) AS rows,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') AS digest FROM public.conciliaciones t
 UNION ALL SELECT 'periodos',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.periodos t
 UNION ALL SELECT 'movimientos',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.movimientos t
 UNION ALL SELECT 'archivos_fuente',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.archivos_fuente t
 UNION ALL SELECT 'firmas_conciliacion',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.firmas_conciliacion t
 UNION ALL SELECT 'conciliacion_historial',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.conciliacion_historial t
 UNION ALL SELECT 'audit_log',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.audit_log t
 UNION ALL SELECT 'notificaciones',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.notificaciones t
 UNION ALL SELECT 'usuarios',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.usuarios t
 UNION ALL SELECT 'grupos_trabajo',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.grupos_trabajo t
 UNION ALL SELECT 'motor_decisiones',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.motor_decisiones t
 UNION ALL SELECT 'matches_agrupados',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.matches_agrupados t
 UNION ALL SELECT 'invitaciones',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM public.invitaciones t
 UNION ALL SELECT 'storage.objects',count(*),encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(t) ORDER BY id),'[]'::jsonb)::text,'UTF8')),'hex') FROM storage.objects t
)
SELECT entity,rows,digest FROM evidence ORDER BY entity;
SELECT 'policy',schemaname,tablename,policyname,permissive,roles::text,cmd,coalesce(qual,''),coalesce(with_check,'') FROM pg_policies WHERE schemaname IN ('public','storage') ORDER BY schemaname,tablename,policyname;
SELECT 'trigger',c.relname,t.tgname,pg_get_triggerdef(t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND NOT t.tgisinternal ORDER BY c.relname,t.tgname;
SELECT 'grant',table_schema,table_name,grantee,privilege_type FROM information_schema.role_table_grants WHERE table_schema IN ('public','storage') AND grantee IN ('anon','authenticated','service_role') ORDER BY table_schema,table_name,grantee,privilege_type;
SELECT 'column_grant',table_schema,table_name,column_name,grantee,privilege_type FROM information_schema.column_privileges WHERE table_schema IN ('public','storage') AND grantee IN ('anon','authenticated','service_role') ORDER BY table_schema,table_name,column_name,grantee,privilege_type;
SELECT 'rpc',p.proname,pg_get_function_identity_arguments(p.oid),p.prosecdef,has_function_privilege('authenticated',p.oid,'EXECUTE'),has_function_privilege('service_role',p.oid,'EXECUTE'),encode(sha256(convert_to(pg_get_functiondef(p.oid),'UTF8')),'hex') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND (p.proname LIKE 'd002_%' OR p.proname LIKE 'd005_%' OR p.proname IN ('cerrar_periodo','set_grupo_activo','set_usuario_activo','get_mi_grupo_id','get_mi_rol')) ORDER BY p.proname,pg_get_function_identity_arguments(p.oid);
