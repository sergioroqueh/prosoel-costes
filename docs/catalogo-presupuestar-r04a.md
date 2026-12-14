# R04A — perfiles técnicos y navegación paramétrica
Fecha: 2026-12-14. Base: 9a95150b5f06f066de4d3bd143829221bae76409.
Estado: PASS auditoría de solo lectura y fixtures; no desplegado ni aprobado para estimaciones.

## Código y alcance
- scripts/catalogo_presupuestar_r04a_audit.sql, commit a75d8e618c6792276ebf6ce028a1cdc7f74a2734. Reutiliza el núcleo R02, tipa atributos numéricos (W, lm, K, A, mA, kA, mm, N, h), conserva identificadores categóricos como IP, polos y conductores, normaliza EMPOTRABLE/EMPOTRADO. Separa compras elegibles de últimas observaciones comerciales por identidad. Detecta discrepancias entre descripciones, atributos o pistas de unidad, sin fusionar proveedores.
- Define perfiles mínimos para 12 subcategorías (downlight, panel, pantalla estanca, campana, proyector, emergencia, magnetotérmico, diferencial, combinado, energía, tubo corrugado, tubo rígido) y un parámetro de navegación. Perfil mínimo completo NO significa equivalencia, ficha completa, unidad validada ni aprobación comercial. No usa precios en resultados, no genera rangos, no modifica registros.
- scripts/test_catalogo_presupuestar_r04a.sql, commit 4ed91073fa4c9223abd4267dd1804438802f4c13: 17/17 casos sintéticos PASS en PostgreSQL real; verificada identidad textual del núcleo de auditoría y fixtures. Incluye potencia simple/múltiple, accesorios, polos 1P+N/2P, sensibilidades, 3G/3X y AS/AS+, tubo + accesorio, múltiples descripciones incompatibles, emergencia, servicios.
- Ejecución inicial del SQL falló por coma faltante en CTE; corregida antes de versionar y pruebas posteriores PASS.

## Resultados agregados reales (solo lectura)
Compra: 5181 identidades; 193 perfiles mínimos completos, 658 incompletos, 1956 perfil no definido, 2254 sin clasificar, 50 conflictos, 70 excluidos. 648 navegables (193 completos + 455 incompletos).
Onelec: 216 identidades; 4 perfiles mínimos completos, 99 incompletos, 70 perfil no definido, 37 sin clasificar, 6 conflictos. 86 navegables (4 completos + 82 incompletos).
Total 5397 identidades de fuentes separadas, 734 navegables, 197 mínimos completos; no deduplicar entre fuentes ni interpretar como fabricantes únicos. Cobertura no equivale a precisión.
Subcategoría (compra/oferta navegables): magnetotérmico 212/11, energía 139/0, diferencial 135/3, downlight 37/16, tubo corrugado 34/6, emergencia 27/11, tubo rígido 26/0, proyector 17/9, combinado 10/1, panel 6/13, pantalla estanca 3/2, campana 2/14.
No hay downlights con todos los atributos mínimos extraídos; navegación por potencia sí, estimación automática no.

## Catálogo maestro iluminación (auditoría local del XLSX v0.1)
01_CATALOGO: 301 fichas, 72 downlight/foco empotrable, 46 aplique, 39 genéricas, 36 tira/línea LED, 35 emergencia. 02_HISTORICO: 448 registros. 129 fichas con marca detectada, 44 modelo, 30 ref fabricante, 140 potencia (18 con múltiples valores separados por punto y coma), 92 flujo, 89 CCT, 87 IP, 146 montaje. 264 con precio de referencia; 238 alcance no explícito y 63 suministro+instalación entre las 301 fichas. Ninguna declara exclusivamente suministro. No utilizar estos precios para estimar coste de material. No se ha cruzado ni importado todavía el catálogo maestro. No publicar el libro, precios, referencias, clientes o obras.
Restricciones de fuente se conservan (incluida restricción HERMAFER); una marca detectada no se considera confirmada automáticamente.

## R04B siguiente
- Enriquecer atributos faltantes con evidencia por campo. Adaptador privado del maestro: cruce exacto fabricante confirmado + referencia, revisión manual si hay ambigüedad, no unir por texto parecido. Mantener aislamiento de precios instalados/alcance desconocido y restricciones de cliente. No adivinar valores.
- Mejorar cobertura de clasificación: códigos de fabricante verificados, variantes normalizadas y abreviaturas reales con revisión privada, perfiles para otras subcategorías; resolver conflictos sin cambiar histórico. Revisar casos de grupos no clasificados y distinguir accesorio/cuerpo.
- Definir perfiles comerciales y técnicos más completos: unidades confirmadas, CPR, material, resistencia, control/regulación, norma de poder de corte, dimensiones, montaje; candidatos de búsqueda no son equivalentes de sustitución.
- R05: rangos por fuente y marca solo sobre comparables revisados, cantidades compatibles, fecha, unidad, RAEE separado, muestra y trazabilidad. estimate_ready=0 hasta aprobación.
- Pendiente R03B.2: parche incremental de importador y ensayo aislado de nuevas escrituras/rollback/concurrencia antes de nueva carga Onelec. El primer lote ya está persistido, no repetir.
Main y producción intactas; no se ha hecho DDL, escritura de datos ni despliegue. Los resultados detallados permanecen privados.
