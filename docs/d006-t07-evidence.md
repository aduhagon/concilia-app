# D006 T07 — evidencia de estabilización

Workflow 51177842255, commit cfabbcf8f0b5b59206e0ba771edae8acd0bfd460: application 158064249186, postgres 158064249547 y rpc 158064249906, todos success. 176/176 tests, lint 99 (59 errores, 40 advertencias). Guardado atómico, cierre, aprobación independiente, reapertura, acceso histórico integrado, fixture RPC y restauración sintética aprobados. No equivale a restauración real ni a prueba específica del tablero.

Siguiente cambio: función compartida de presentación monetaria en ambas vistas del tablero, sin alterar motor ni tolerancias. Casos unitarios de cero, subpeso con signo, ausencia, no finitos y redondeo subcentavo sin indicador de cero. Pendiente ejecución CI y comprobación visual específica.

## Regresión del helper compartido

Commit acb00129817dd9d0a6e42cb6400ebe671610ed00, workflow 51182311567: postgres 158079688159, application 158079688530, rpc 158079688571, todos success. 189/189 pruebas, incluyendo 13/13 de diferencia-dashboard.test.ts; npm reportó 0 vulnerabilidades; lint 99 (59 errores, 40 advertencias). Browser sintético guardado, cierre, aprobación y reapertura PASS; acceso histórico integrado y fixture RPC PASS. Ambas vistas invocan el helper compartido según revisión de código; comprobación visual específica pendiente. No se modificó producción.

## Auditoría: regresión general

Commit ff97a5d3ca6bee2381782807d8be78e056f0d1c3, workflow 51182981391: application 158082024223, postgres 158082024644, rpc 158082024653 success. 189/189 tests, npm 0 vulnerabilidades reportadas, lint 98 (58 errores, 40 advertencias). Browser guardado/cierre/aprobación/reapertura, acceso histórico integrado y fixture RPC PASS. La regresión general no demuestra específicamente fallo de consulta de auditoría, reintento, exportación bloqueada ni respuesta obsoleta; esos casos siguen pendientes.

## Auditoría: regresión específica de navegador

Commit 0e3ff32ffedf67f7b30dcb6c008922150ac3a475, workflow 51183569763: postgres 158084060364, application 158084060890, rpc 158084060994, todos success. 189/189 tests, lint 98 (58 errores, 40 advertencias), npm 0 vulnerabilidades reportadas. D006 AUDIT PASS: failure distinct from empty, export blocked during error and retry, recovered data, no writes. Acceso histórico y fixture RPC PASS. Adaptador HTTP sintético, no prueba de RLS de auditoría real ni de respuesta obsoleta; estas limitaciones permanecen.

## Tablero: regresión de loaders

Commit bf307ee4e75f6ec8cdd03212618064f4088881b3, workflow 51184107041: postgres 158085927060, application 158085927875, rpc 158085927912 success. 189/189 tests, lint 95 (55 errores, 40 advertencias), reducción de tres errores; sin líneas react-hooks/immutability en log. npm 0 vulnerabilidades reportadas. D006 AUDIT PASS, acceso histórico, fixture RPC y restauración sintética PASS. Respuestas obsoletas y fallos específicos de tablero aún sin prueba dedicada.

## CSV de auditoría

Commit 55587839496f3626dac70df04e651357069ab7f3, workflow 51189298515 (2026-12-22): application 158103913455, rpc 158103914105, postgres 158103914160 success. 201/201 tests, CSV 12/12, lint 95 (55 errores, 40 advertencias), npm 0 vulnerabilidades reportadas. D006 AUDIT PASS, fixture RPC, acceso histórico y restauración sintética PASS. CSV escapa comillas y neutraliza fórmulas mediante prefijo apóstrofo; no modifica registros originales. Pendiente validación en Excel real y prueba específica de respuestas obsoletas.

## Vigencia de consultas y evaluación T07 — 2026-12-22

Commit 1498c7279d9bca68fb4915550ac094683ee1f759, workflow 51198248337: application 158134445649, postgres 158134445036, rpc 158134445626, todos success. 204/204 tests; consulta-vigente.test.ts 3/3; npm 0 vulnerabilidades reportadas; lint 95 (55 errores, 40 advertencias), sin incremento. D006 AUDIT PASS, fixture RPC, acceso histórico integrado y restauración sintética PASS. Browser: importación XLSX, guardado atómico, cierre, aprobación independiente, reapertura y PDF PASS.

Los workflows 51192720904 y 51193288767 fallaron en la prueba de navegación: primero enlace no disponible para el supervisor, luego retorno por historial con pantalla Cargando. No se comprobó sobrescritura obsoleta. Se sustituyó esa prueba por tres pruebas deterministas del helper efectivamente utilizado por auditoría: éxito y error obsoletos ignorados tras invalidación, error vigente finaliza correctamente. Se conserva smoke de auditoría. No se afirma PASS de navegación ni cobertura integral de todos los módulos.

Evaluación: control lógico de vigencia aprobado; navegación Next.js con solicitud pendiente sigue sin validación integral (riesgo de disponibilidad de pantalla, no corrupción demostrada). Pendientes: prueba de navegación real con rol autorizado y consulta demorada, RLS real de auditoría, apertura CSV en Excel real, fallos específicos y verificación visual del tablero. Lint residual incluye tipos any y efectos/render en pantallas operativas; no es evidencia de fallo funcional por sí mismo ni se considera todo cosmético. T07: regresión técnica aprobada, cierre definitivo condicionado a evaluación/aceptación explícita de estos riesgos o evidencia adicional. No publicar ni modificar producción.

## Registro de auditoría: detección de errores

Commit 9d10e26ff457598cb0e07d58b2281d5c696b9af5, workflow 51202069411: postgres 158147355150, application 158147355786, rpc 158147355794 success. 204/204 tests, npm 0 vulnerabilidades reportadas, lint 95 (55 errores, 40 advertencias), D006 AUDIT PASS, acceso histórico y fixture RPC PASS. Regresión general; no demuestra específicamente errores de inserción o identidad del helper registrar. Pendiente prueba dedicada y revisión de aislamiento de ambas tablas. Sin cambios en producción.

## Pruebas específicas y catálogo de auditoría

Commit 5480bfed8a9a81285e91cf2f66dfc570b4ffad94; workflow 51203771549: application 158153031367, postgres 158153030717, rpc 158153031330 success. 209/209, cinco pruebas de auditoria.test.ts aprobadas, lint 95 (55 errores, 40 advertencias), D006 AUDIT PASS. Cliente simulado, no prueba RLS real.
Consulta de catálogo de producción exclusivamente lectura: ambas tablas RLS activado; audit_log SELECT mismo grupo y admin/supervisor, INSERT mismo grupo y usuario auth.uid(); auditoria SELECT superadmin o usuario del mismo grupo, INSERT usuario auth.uid(). Grants authenticated INSERT/UPDATE/DELETE y anon SELECT presentes, sin políticas UPDATE/DELETE ni anon SELECT observadas. No equivale a acceso efectivo; pendiente evaluar helpers, TRUNCATE y escritura directa transaccional. Fixture de lectura audit_log e5b950eb8ec66beb55715b9306af91ec39209eb5, workflow 51210034314 aún en ejecución al registrar. No se modificó producción.

## Aislamiento transaccional de lectura

Workflow 51210034314: application 209/209 y RPC success, postgres failure por delimitadores SQL de fixture. Corrección definitiva 6ed7cb646b708fa72692731c02ca399d2d59b338. Workflow 51210507751: rpc 158175698481, postgres 158175699147, application 158175699257 success. Logs postgres: D006 transactional audit read fixture PASS y D006 integrated historical access PASS. Política SELECT observada reproducida en transacción desechable con rollback: supervisor propio visible, supervisor ajeno y operador sin acceso. No prueba la segunda tabla ni escritura directa ni acceso HTTP real. Sin cambios productivos.

## Auditoría operativa: proyección mínima

Workflow 51213493820 falló postgres por permiso de lectura usuarios ausente en fixture. Corrección a09e2a5de664185c242325c087936e9c278883e4 concede SELECT(id,grupo_id) solo en transacción desechable. Workflow 51214232512: application 158188156132, postgres 158188156647, rpc 158188156950 success. Logs postgres: D006 operational audit projection PASS, D006 transactional audit read fixture PASS, D006 integrated historical access PASS. Proyección operativa valida lectura propia, aislamiento cruzado, rechazo de suplantación, inserción propia y ausencia de modificación/eliminación. No reproduce excepción superadmin ni todos los grants/RLS reales de usuarios ni API HTTP. Pendiente escritura directa audit_log. Sin cambios productivos.
