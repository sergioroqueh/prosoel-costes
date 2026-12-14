# R03B — lector local y almacenamiento candidato
Fecha: 2026-12-14. Continuación de R03A. Estado: PASS del lector aislado; HOLD del almacenamiento y la integración.

## Hecho y verificado
- Lector offline scripts/catalog_offer_xlsx.py, commit 41baf07a720488089ad3f4224b90d8a0f3e90c55. Calcula SHA-256 sobre los bytes del XLSX y PDF; lee Histórico, Condiciones y Control PDF desde fila 4. Preserva referencias textuales y localizadores de fila, convierte fechas 1900, rechaza errores de celdas, fórmulas sin valor cacheado, referencias numéricas ambiguas, hojas ausentes, filas discontinuas y archivos fuera de límites. No ejecuta fórmulas ni verifica correspondencia semántica entre el XLSX y el PDF.
- 12/12 pruebas Python locales con fixtures exclusivamente sintéticos, versionadas en d4c4af23e40355cc786f072ff23f8a791e68f300. Los hashes Git de los dos archivos locales coinciden con los blobs leídos de la rama.
- Corrección en scripts/catalog_offer_r03b_schema.sql: diferencia de importe absoluta igual que el motor JavaScript (commit 134d6b519fa1c2dcbf70ff9d5d521799de399099). Lectura posterior del blob idéntica. No ejecutada en PostgreSQL.
- Datos reales previamente auditados en R03A/R03B, según continuidad recuperada: 339 líneas de precio, 216 referencias, 7 condiciones, 26 controles. No se repitió esta auditoría en el nuevo chat: los dos documentos originales no estaban disponibles en el entorno de trabajo.
- No se ha modificado main, producción, histórico de compras ni datos de ofertas. No se han publicado documentos, precios ni referencias reales.

## Ejecución local
Desde la raíz del repositorio, en un entorno privado:
    python -m unittest discover -s scripts -p test_catalog_offer_xlsx.py -v
    python scripts/catalog_offer_xlsx.py RUTA_PRIVADA_XLSX RUTA_PRIVADA_PDF
El segundo comando emite JSON con datos comerciales: redirigir exclusivamente a un archivo privado fuera del repositorio. Contiene matrices con cabecera para prepareOfferBatch; no es todavía el payload RPC. El motor JavaScript debe validar las cabeceras, cálculos, fechas y controles antes de preparar la carga; no publicar su salida ni incluirla en commits o CI.

## Próximo paso R03B.2
1. Conectar lector al motor prepareOfferBatch y generar payload sin cabeceras solo tras una previsualización sin rechazos. Validar sintéticos y después los archivos originales, con recuentos esperados y diferencias documentadas.
2. Verificar SQL en PostgreSQL aislado: dos identidades autenticadas y anon, permisos, RLS de tablas/vista, importación idempotente, conflictos, rollback, concurrencia, fechas, importes y duplicados. Revisar coherencia de normalización cliente/servidor, revisión comercial y documentación de procedencia.
3. No cargar ofertas reales hasta completar las pruebas de aislamiento y revisar documentalmente las condiciones. estimate_ready=0 hasta aprobación.
4. R04: filtros de comparabilidad, clasificación técnica y rangos por categoría, marca y unidad. Compras reales y ofertas separadas; caducadas identificadas, sin rangos inventados ni mezcla con suministro e instalación.

No desplegar ni fusionar main automáticamente.
