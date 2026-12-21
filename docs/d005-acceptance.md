# D005 — Protocolo de aceptación del MVP
Estado: NO-GO. No usar datos productivos sin autorización. Ejecutar en entorno aislado con dos grupos y roles separados. Registrar versión exacta, responsable, fecha, entradas anonimizadas, resultado esperado independiente, resultado observado, evidencia y decisión.
## Casos funcionales
| ID | Escenario | Resultado esperado | Estado |
|---|---|---|---|
| U01 | Importación bilateral representativa ARS y USD | Todas las filas conservadas, importes y signos correctos | Pendiente datos |
| U02 | Coincidencias de clave única, duplicados y moneda distinta | Sin falsos positivos; ambiguos pendientes | Pendiente aceptación |
| U03 | Agrupaciones N:1/1:N con alternativas y búsqueda incompleta | No reutilización, incertidumbre sin sugerencia | Pendiente aceptación |
| U04 | Saldos inicial/final, TC, ajustes, arrastre | Papel coincide con cálculo independiente en ARS/USD | Pendiente datos |
| U05 | Reemplazar archivo, plantilla, cuenta o período después de calcular | Resultado inválido; nueva ejecución necesaria | Pendiente CI/UI |
| U06 | Guardado, pérdida de respuesta y reintento | Sin duplicado ni pérdida; verificación de evidencia | Pendiente aceptación |
| U07 | Cierre operativo, aprobación independiente y reapertura | Identidad, historial, firmas y notificaciones correctas | Pendiente aceptación |
| U08 | Grupo ajeno, usuario inactivo, sesión suspendida e invitación manipulada | Denegación sin efectos | Pendiente RLS real |
| U09 | Cierre de período con pendientes y cobertura de cuentas | Rechazo de pendientes; verificar lista esperada | Pendiente criterio |
| U10 | Exportación y lectura del historial | Totales y estados coherentes con registro | Pendiente aceptación |
| U11 | Restauración aislada | Conteos, hashes, permisos y acceso verificados | Pendiente respaldo real |
| U12 | Escritorio y móvil | Sin bloqueo funcional, revisión humana | Pendiente usuario |
## Criterios de salida
Cero hallazgos críticos/altos sin resolver o mitigación aceptada expresamente; cero falsos positivos en muestra etiquetada; 100% filas de movimientos explicadas (incluyendo desconocidas); diferencias de cálculo dentro de tolerancia acordada; integridad de firmas e historial; pruebas de permisos y restauración verificadas; responsable contable aprueba. No utilizar porcentaje de hitos como permiso de publicación.
## Datos requeridos
Dos extractos representativos anonimizados de la misma cuenta y período; encabezados originales, formatos, signos, moneda, saldos y TC; resultado manual esperado por el responsable. No subir datos sensibles al repositorio público. Puede utilizarse copia sintética con estructura equivalente para primera ronda; no sustituye aceptación representativa.
## Registro
Caso | versión | fecha | entrada | esperado | obtenido | evidencia | resultado | responsable | defecto / resolución.
