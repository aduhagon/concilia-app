# D006 T07 — evidencia de estabilización

Workflow 51177842255, commit cfabbcf8f0b5b59206e0ba771edae8acd0bfd460: application 158064249186, postgres 158064249547 y rpc 158064249906, todos success. 176/176 tests, lint 99 (59 errores, 40 advertencias). Guardado atómico, cierre, aprobación independiente, reapertura, acceso histórico integrado, fixture RPC y restauración sintética aprobados. No equivale a restauración real ni a prueba específica del tablero.

Siguiente cambio: función compartida de presentación monetaria en ambas vistas del tablero, sin alterar motor ni tolerancias. Casos unitarios de cero, subpeso con signo, ausencia, no finitos y redondeo subcentavo sin indicador de cero. Pendiente ejecución CI y comprobación visual específica.
