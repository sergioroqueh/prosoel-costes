# R03A — Banco de ofertas comerciales: validación y consolidación
Fecha: 2026-12-14. Motor puro: app/static/catalog_offer_import.mjs.
Commit motor final: 27b9b924ee431c64a1943313d7ac2f05c76ebbe2.
Estado: PASS previsualización privada, no desplegado ni persistido.

## Contrato de entrada
Matrices con cabecera incluida (fila 4 en formato R01): Histórico, Condiciones, Control PDF. El lector XLSX deberá verificar sistema de fecha 1900, conservar códigos como texto y rechazar errores de celdas y fórmulas sin valor disponible. El motor recibe SHA-256 del XLSX y PDF; el adaptador debe calcularlos de los bytes reales, no aceptar una afirmación del usuario como comprobación criptográfica. Actualmente la lectura real fue externa al módulo, con las matrices del archivo original.
El motor no lee directamente PDF ni XLSX; no sube ficheros ni escribe datos.
Fuente: proveedor, fabricante indicado, referencia exacta (con ceros iniciales), unidad comercial, fecha de emisión, oferta, condición y datos de precio. No transforma unidades ni interpreta condiciones libres. Mantiene descuentos fraccionarios, neto y RAEE separados; descuentos sin precio se conservan aparte. No añade IVA ni presume margen comercial.
La identidad provisional agrupa proveedor + marca + referencia + unidad; no acredita identidad técnica ni equivalencia entre fabricantes. El fingerprint distingue hechos de oferta, no incluye página de procedencia. Se conservan localizadores y observaciones. Una variación del mismo evento se marca como conflicto. Las alternativas del mismo día se conservan. Se excluyen fechas futuras de la selección actual.

## Pruebas ejecutadas
- Node 22: 15/15 pruebas sintéticas en entorno local. Código del motor idéntico al blob de GitHub (79006adb79cf1454ff651eec753df680e3e06a9f).
- Validación privada del libro real: se verificaron las tres hojas; todas las líneas de precio y condiciones fueron procesadas sin rechazos. Doble carga del lote y copia con hash distinto simulado: las observaciones y condiciones únicas no aumentaron.
- No se almacenaron importes, registros de oferta ni archivos reales en GitHub; los tests contienen solo datos sintéticos.
- Todos los registros se mantienen pendientes de revisión de fuente; estimate_ready=0. No constituye validación visual independiente de cada referencia ni de la unidad comercial.

## R03B — persistencia privada y lector XLSX
Propuesta de tablas separadas del histórico: lotes (proveedor, hash de XLSX, hash de PDF, fecha, usuario, estado de revisión); observaciones (hechos de precio con identidad y huella recalculadas en servidor, fecha, validez, unidad, bruto, descuento, neto, RAEE, condición, descripción); fuentes (lote + hoja + fila + página, notas/control, vínculo a observación); condiciones sin precio (tabla separada); revisión comercial (unidad confirmada, restricciones estructuradas, decisión, responsable y fecha).
Importar en transacción idempotente, con bloqueo de lote concurrente y vista previa antes de confirmar; nunca confiar en identificadores, flags, cálculos, hashes de hechos o estado aprobados por cliente. Una revisión de hechos no sobrescribe históricos. Mantener el dato original y revisiones auditablemente.
Aislamiento: usuario piloto existente verificado en servidor, grants mínimos, RLS en todas las tablas, cero acceso anon, ninguna clave privilegiada en navegador. No publicar datos reales en repo público, páginas estáticas, CI o logs. Probar con dos identidades autenticadas y anon, incluidos RPC, insert/update/delete y lectura de vistas, antes de integrar datos reales. Validar deduplicación concurrente, transacción atómica y rollback.
Crear lector local de XLSX, integrar previsualización, preparar migración con CLI/entorno aislado y verificar seguridad; no activar en main hasta completar pruebas. No se ha ejecutado DDL ni se han cargado datos en Supabase.
R04 consumirá observaciones revisadas y clasificación técnica; aún no calcular rangos ni mezclar compra con oferta.
