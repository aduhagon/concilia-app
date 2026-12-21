# Concilia — Manual funcional MVP (candidato D005)
Estado: borrador para aceptación; no es una versión publicada.
## Objetivo
Conciliar cuentas corrientes entre compañía y contraparte con dos archivos Excel, identificar diferencias, conservar evidencia y separar preparación de aprobación.
## Roles
Operativo: prepara, revisa y cierra operativamente. Supervisor: controla, aprueba de manera independiente o reabre con motivo. Administrador: configura datos maestros y permisos según alcance. Superadministrador: administración de organizaciones. La interfaz no sustituye los controles de autorización del servidor.
## Preparación
1. Verificar usuario activo y organización habilitada. Ingresar con credenciales propias.
2. Configurar sociedad, contraparte y cuenta. En Plantillas definir las columnas de ambos archivos, los tipos documentales, moneda, signo y reglas de coincidencia; confirmar tolerancia ARS y ventana de fechas. No reutilizar plantillas sin comprobar los encabezados.
3. Seleccionar período abierto. Verificar saldos iniciales y finales de ambas partes, en ARS y USD, y tipo de cambio aplicable. Los saldos de períodos anteriores son referencias, no evidencia suficiente.
## Ejecución
1. En Nueva conciliación elegir contraparte, cuenta y período; cargar Excel compañía y contraparte. Mantener los archivos originales.
2. Ejecutar conciliación. Los problemas de mapeo, fechas o valores requieren corregir la fuente o plantilla y repetir. No ignorar filas desconocidas.
3. Revisar movimientos, decisiones del motor y sugerencias agrupadas. Una sugerencia no equivale a aprobación. Verificar signo, moneda, importes, fechas y soporte. Las búsquedas incompletas no producen sugerencias confiables.
4. Clasificar pendientes por su causa real; registrar ajustes manuales con justificación. Revisar el papel de conciliación y el residual en ambas monedas. No usar ajustes para ocultar diferencias.
5. Si cambia cualquier archivo, cuenta, contraparte, plantilla o período, volver a ejecutar. Revisar nuevamente los saldos y ajustes manuales conservados.
6. Guardar una vez y verificar el registro en Conciliaciones. Si la respuesta es incierta, comprobar que no se haya guardado antes de repetir.
## Cierre y aprobación
El cierre operativo exige identidad y contraseña. Un supervisor o administrador independiente del preparador y del responsable de cierre verifica fuentes, saldos, decisiones, excepciones y soporte antes de aprobar. La contraseña autenticada y la huella de evidencia no equivalen a una firma digital certificada. Si existe un error, reabrir con motivo cuando el período esté abierto y conservar el historial. La edición integral posterior a reapertura no está validada para MVP.
El cierre del período requiere al menos una conciliación y todas las registradas aprobadas. El responsable debe verificar además que no falten cuentas obligatorias: cobertura automática de cuentas esperadas pendiente. No existe flujo validado de reapertura de período cerrado.
## Consultas y soporte
Usar Conciliaciones, Supervisor y Auditoría para revisar estado y evidencia. Exportar desde la pantalla correspondiente cuando esté disponible; verificar que coincide con la versión revisada. Mantener confidenciales los archivos y links de invitación.
Si falla una activación, no restablecer una cuenta existente mediante una invitación nueva. Escalar al administrador para revisión. Empresas suspendidas no deben operar; las reactivaciones conservan inhabilitaciones individuales, sujetas a aceptación integral.
## Exclusiones y límites
Comparador independiente, cobertura automática de cuentas esperadas, recuperación de períodos cerrados, validación completa de RLS real, recuperación productiva y aceptación con datos representativos no se consideran cerrados por este manual.

Los saldos previos se muestran como referencia y requieren copia explícita; nunca se autocompletan ni se reutiliza automáticamente el tipo de cambio anterior. Si falta un saldo, ingresarlo con soporte.

El borrador de Nueva conciliación es temporal por sesión de usuario y organización. No se guarda en el almacenamiento local del navegador; si se recarga la página, se sale de ella o se cambia de sesión, se deberá preparar nuevamente. Una conciliación guardada en el servidor no se afecta por ese cambio. Los borradores locales de versiones anteriores no se recuperan.
