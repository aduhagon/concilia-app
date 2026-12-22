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
