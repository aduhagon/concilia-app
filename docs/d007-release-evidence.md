# D007 — Evidencia de cierre técnico

## Alcance
Productividad local en la revisión de conciliaciones. Sin migraciones nuevas previstas, sin publicación ni cambios productivos autorizados en D007.

## Evidencia verificada
- 51235810157: success, indicadores iniciales.
- 51235923256: success, decisiones humanas.
- 51236197847: success, temporizador (regresión general).
- 51236302923: success, simulador (regresión general).
- 51236518479: success, panel unificado.
- 51236677425: success, pruebas unitarias específicas de intervalo activo y comparación de esfuerzo, commit 6e1b975ea2a08346f65ce1422afc06c9f4cd94e8.

## Candidato funcional
c780f469ac7fbb8e266e89db534bee404d173f69. Workflow integral 51236801407, job 158263271315: success; logs confirman 215/215, 0 vulnerabilidades reportadas, panel y simulador PASS, guardado/cierre/aprobación/reapertura PASS.

## Límites
Tiempo activo estimado con ventana de 60 segundos; no equivale a tiempo humano real. Decisiones son conteos actuales. Simulador local USD, sin persistencia; valor de capacidad no equivale a ahorro efectivo. Proyección depende de tiempos comparables y frecuencia. El piloto representativo y la inspección visual humana siguen pendientes. Las pruebas de navegador descritas abajo complementan las pruebas unitarias, sin demostrar foco real en todos los dispositivos ni inactividad fuera de la aplicación.

## Cierre técnico — 2026-12-23

- Base productiva comprobada por lectura: main 1f16ca3012594d20cbde0776ad4dce25fbaf9b6e; despliegue Vercel dpl_3kyrmTy5zDHSMYAaKkUKTBL1ewSt READY production, alias concilia-app-seven.vercel.app. Supabase abebyyuhkyrydivwpcaa: cuatro RPC con guardas D006 detectadas y ejecución anon denegada; audit_log sin INSERT/UPDATE/DELETE/TRUNCATE para anon/authenticated, service_role conserva grants. No DDL/DML productivo.
- Candidato técnico dce8129657d28bb418ffc22f8adc446774a1bfa2, workflow 51327782572, job 158566959274: success. Logs: compilación, TypeScript, 215/215, npm audit 0 vulnerabilidades reportadas, lint 95 (55 errores/40 advertencias), sin incremento. Chromium y PostgreSQL desechable, adaptador HTTP sintético.
- Timer montado: actividad acumula, blur simulado pausa, actividad reanuda, nueva ejecución reinicia contador y cuatro entradas económicas. No se comprobó cambio de pestaña real, ventana completa de 60 s en navegador ni todos los dispositivos; intervalo unitario cubre límite e inactividad.
- Panel sin desbordamiento horizontal, cuatro entradas dentro del panel, a 390/768/1366/1920 px (scrollWidth=clientWidth: 336/714/1312/1756). Verificación geométrica, no aceptación visual humana.
- Simulación 90/30 min, 15 USD/h, 80 casos/mes: 66.7%, USD 1200/mes bajo supuestos; no ahorro comprobado. Regresión de importación XLSX, guardado atómico, cierre, aprobación independiente, reapertura, PDF y auditoría PASS.
- Comparación con main: D007 modifica página nueva, helper y pruebas de productividad, smoke, workflow y documentos. Sin paquete SQL ni modificación del motor, autenticación o datos. Alcance técnico congelado.

## Puerta de publicación y reversión

T05 técnico alcanzado con salvedades. Antes de cualquier publicación: confirmar HEAD y diff, versión productiva/rollback disponible, respaldo vigente, autorización explícita y ausencia de cambios de esquema; publicar solo aplicación. Ante defecto, detener operaciones afectadas y regresar al despliegue productivo anterior D006 autorizado, revisar compatibilidad y verificar acceso/guardado sin eliminar registros ni revertir datos. No fusionar main ni desplegar en este trabajo.

T01 acceso autenticado real, T02 línea base humana y medición, T03 priorización de fricciones con datos, T04 corrección basada en piloto y aceptación representativa requieren participación del titular (ver protocolo). Los resultados sintéticos cierran verificación técnica del alcance implementado, no la meta de 50% ni aceptación comercial. Mantener separación entre publicación técnica y piloto real. Sin costos adicionales contratados.
