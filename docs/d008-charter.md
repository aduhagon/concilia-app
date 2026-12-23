# D008 — Aprendizaje supervisado
Base D007 productiva dd4a1b3c7290982c188c13a0e3dee4f633bc52ca. Exclusivamente desarrollo; prohibido publicar, modificar producción o contratar servicios.
## T01 inventario real
- src/app/nueva/page.tsx: usuario clasifica pendientes; el guardado transforma esa clasificación a movimientos.estado_conciliacion. La aprobación independiente firma la conciliación y sus movimientos (d002_evidence_hash). Fuente elegible inicial: clasificación contable explícita de pendiente.
- matches_agrupados: acepta mediante revisión humana y conserva actor; rechazo actual es estado local. Fuera del primer modelo: no aprender agrupaciones ni inferir negativos inexistentes.
- motor_decisiones: salida del motor, no supervisión humana; excluir. Ajustes manuales: evidencia específica, no regla generalizable; excluir. Texto libre y claves/documentos no forman parte de las características.
## Criterio
Memoria derivada, no almacén duplicado: solo conciliaciones actualmente aprobadas, firma independiente vigente por hash, organización y cuenta idénticas, períodos anteriores, tipo normalizado/original, origen, moneda y signos iguales. Un voto por período no por fila; abstenerse con conflicto o menos de tres períodos concordantes. Confianza es frecuencia histórica, no probabilidad calibrada. Aceptación explícita propone una clasificación del borrador, no match ni cierre; rechazo no entrena; corrección manual queda sujeta a futura aprobación. Nunca cambiar automáticamente motor, saldos, tolerancias o conciliaciones aprobadas. No usar datos reales en CI. Meta 95% precisión en piloto, no evidencia actual.
## Puertas
T02 memoria y autorización en SQL aislado, T03 motor puro, T04 interfaz y feedback, T05 procedencia y evidencia, T06 pruebas desechables con regresión, T07 cierre técnico más piloto representativo. No aprobar publicación por pruebas sintéticas únicamente.
