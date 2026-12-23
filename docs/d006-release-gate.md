# D006 — Criterios de cierre y liberación

Alcance congelado. No publicar, fusionar main ni modificar producción sin autorización.

| Bloque | Evidencia disponible | Criterio pendiente |
|---|---|---|
| T07 | 209 pruebas aprobadas; lectura transaccional fixture PASS | Validar fixture operativo, escritura transaccional y riesgos materiales; documentar limitaciones |
| T08 | docs/d005-manual-funcional.md | Adenda D006: errores, reintento, exportación y límites de auditoría |
| T09 | Recuperación sintética aprobada, respaldo D005 documentado | Cierre documental con salvedad: restauración sintética aprobada; restauración integral real y RTO/RPO no medidos, diferidos a contingencia controlada |
| T10 | MVP D005 publicado | Piloto controlado con Excel representativo, revisión contable independiente y aceptación documentada |

No convertir lint residual, ajustes estéticos o nuevas funciones en requisitos de cierre salvo defecto material demostrado. No declarar restauración real, Excel real o RLS productiva probados a partir de simulaciones.

## Adenda operativa T08
Ante error de carga, reintentar; no interpretar error como ausencia de registros. La exportación de auditoría queda bloqueada mientras carga o falla la consulta. La pantalla consulta hasta 500 registros recientes; el CSV no constituye respaldo integral. Los textos potencialmente interpretables como fórmulas se neutralizan; verificar apertura en Excel durante piloto. El tablero distingue diferencia desconocida de cero exacto. El registro operativo es de mejor esfuerzo y no sustituye la evidencia transaccional.

## Piloto T10
Usar datos autorizados de una organización, archivos representativos, conciliación manual independiente y comparación de totales, diferencias, excepciones y firmas. Cero diferencias inexplicadas, cero accesos cruzados y cero pérdida de registros como criterios de aceptación. Registrar incidencias y suspender ante defecto material. No prometer certificación ni recuperación comprobada sin evidencia.

Estado: regresión técnica integrada aprobada; T08 adenda y T10 protocolo de piloto documentados. No autorización de producción ni aceptación del piloto real.

## T09 — Runbook de contingencia
Responsable: administrador autorizado del proyecto. Ante pérdida o corrupción, suspender escrituras, identificar incidente y punto de recuperación, preservar evidencias y verificar disponibilidad del respaldo. Restaurar primero en entorno aislado autorizado; comprobar esquema, conteos, huellas de registros críticos, Auth y archivos Storage, permisos y conciliación de muestra. Registrar duración y pérdida potencial de datos. Autorizar recuperación productiva por separado y verificar antes de reabrir operaciones. No contratar recursos ni ejecutar restauración productiva como parte de D006. Cierre documental con salvedad acordada; no equivale a recuperación integral real comprobada.

## Evidencia final de regresión
Candidato ensayado 77ec862a9500a3b6c6740c796c925586efab3e94; workflow 51222582385: postgres 158215988497, application 158215988818, rpc 158215989011 success. Guardado, transiciones, cierre y evidencia audit_log bajo revocación candidata aprobados; denegación directa y lectura fixture aprobadas. T07 regresión integrada cerrada; antes de publicación verificar dependencias restantes de escritura audit_log y grants efectivos productivos, consolidar SQL de liberación y autorización. No se afirma cobertura completa de RLS real, navegación, Excel real ni restauración integral. T08 y T10 cierre documental, piloto pendiente. T09 salvedad acordada. Sin cambios productivos.

## Preflight productivo de auditoría (solo lectura)
Catálogo confirma SELECT/INSERT/UPDATE/DELETE/TRUNCATE concedidos a anon, authenticated y service_role en public.audit_log. TRUNCATE no está sujeto a RLS. Tres funciones públicas referencian audit_log: cerrar_periodo SECURITY DEFINER propietario postgres; d002_guardar_conciliacion y d002_transicion_conciliacion SECURITY INVOKER propietario postgres. Mantener permisos service_role. Pendiente revisar llamadas directas en aplicación y consolidar paquete. No se ejecutó DDL ni DML productivo.
