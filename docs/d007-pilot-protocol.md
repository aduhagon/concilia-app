# D007 — Protocolo de piloto

## Diseño
Tres casos representativos: simple, mixto con excepciones, agrupaciones/ambigüedad. Mismos archivos, período, reglas y saldos para manual y Concilia. Referencia revisada independientemente. Alternar orden cuando sea posible para reducir aprendizaje. Usar copias anonimizadas en pruebas; no subir datos reales a GitHub. No generar movimientos productivos de prueba sin autorización.

## Registro por caso
ID anónimo; cantidad filas compañía/contraparte; formato; tiempo manual activo min; tiempo Concilia activo min (preparación, importación, revisión, corrección, cierre); tiempo total de ambos; movimientos elegibles; movimientos automáticos correctos; falsos positivos; excepciones; retrabajo min; diferencia inexplicada; evidencia de trazabilidad; observación; severidad.

## Fórmulas
Reducción = 1 - suma tiempo activo Concilia / suma tiempo activo manual, si denominador positivo. Automatización correcta = movimientos elegibles correctamente resueltos sin intervención / movimientos elegibles; contar cada fila una vez, incluyendo agrupaciones. Reportar falsos positivos por separado; no excluir excepciones para inflar tasa. Retrabajo incluido en tiempo activo, no sumarlo dos veces. Capacidad liberada no equivale a ahorro efectivo.

## Aceptación
Meta reducción >=50%, cero diferencias inexplicadas, cero pérdida de trazabilidad, cero falsos positivos aceptados. Tres casos mínimos exploratorios, no inferencia estadística. Si falla, clasificar causa y corregir solo defectos materiales; repetir caso afectado. No relajar controles.

## Evidencia existente
D006 209/209; baseline sintético cuatro movimientos, 318.41 ms segmentos técnicos, no tiempo humano ni producción. No usarlo para afirmar ahorro. D006 Vercel READY y alias confirmado; operación autenticada pendiente.

## Próxima tarea
Inventariar instrumentación existente y preparar medición local sin persistir datos sensibles. Requiere archivos representativos y medición manual del titular para completar piloto real.
