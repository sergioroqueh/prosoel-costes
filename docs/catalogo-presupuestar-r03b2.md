# R03B.2 — integración local y reconciliación del estado real
Fecha: 2026-12-14. Base exacta: 2a1590fd26f46981602279137a0d81e9431b10eb.
Estado: PASS lector -> motor -> payload y auditoría de solo lectura RLS/idempotencia real; HOLD corrección incremental y prueba aislada de nuevas escrituras.

## Implementación comprobada
- scripts/catalog_offer_prepare.mjs, commit 680c458ab09ddfd91c5fb4a3201e3ccfe44bc: llama al lector Python local, valida con prepareOfferBatch, comprueba límites y formatos de almacenamiento, elimina exclusivamente las cabeceras para el payload, conserva filas de procedencia, no emite datos comerciales por consola. Sin red ni escrituras SQL. Exportación local explícita, sin sobrescribir y fuera del repositorio.
- tests/catalog_offer_prepare.test.mjs, commit 2416914f076bc99dbc35e9db4277e67489eaba73: 13/13 pruebas nuevas PASS con Node 22, incluida generación de XLSX sintético, lectura Python y CLI. Los blobs de los archivos probados coinciden exactamente con GitHub; también los del lector y motor anteriores.
- Para nuevas ofertas, ejecutar desde raíz: node scripts/catalog_offer_prepare.mjs RUTA_PRIVADA_XLSX RUTA_PRIVADA_PDF --as-of AAAA-MM-DD
- Para generar payload privado, añadir --out RUTA_JSON_PRIVADA_FUERA_DEL_REPO. No subirlo a GitHub ni compartirlo por consola. No es una importación automática.

## Reconciliación de continuidad (fuente: consultas reales de solo lectura)
El primer lote YA está en Supabase PostgreSQL 17.11, independientemente de lo que indicaba el checkpoint anterior. Existe el esquema R03B, con 1 lote, 339 hechos de precio, 7 condiciones, 346 filas de procedencia, 216 identidades y 216 combinaciones proveedor/marca/referencia, 26 controles documentales y 1 usuario piloto. La vista última oferta devuelve 222 observaciones (109 vigentes, 28 caducadas, 85 sin fecha de validez), ninguna estimate_ready. Las alternativas del mismo día se conservan. No volver a importar el primer lote.
- RLS activo en las tres tablas públicas y allowlist privada; vista security_invoker; anon sin SELECT ni EXECUTE; authenticated sin INSERT/UPDATE/DELETE directos.
- PASS real en transacción BEGIN READ ONLY / ROLLBACK: usuario piloto ve 346 hechos y procedencias, el usuario autenticado no piloto ve cero filas en tablas y vista, anon recibe insufficient_privilege. Se emularon claims/roles de PostgreSQL, no una sesión HTTP real.
- PASS real en otra transacción READ ONLY / ROLLBACK: reconstrucción del lote a partir de filas guardadas sin exportar datos, RPC devuelve mismo batch_id, existing_batch=true y cero nuevos hechos/procedencias; mismo hash con contenido cambiado rechazado; RPC pública y privada deniegan no piloto, RPC pública deniega anon. Sin nuevas escrituras.
- La corrección absoluta de diferencia de importes del repo anterior NO está instalada en la RPC real (todavía usa diferencia con signo). Los 339 precios existentes pasan ambas reglas con la tolerancia actual. No modificar datos existentes.
- scripts/catalog_offer_r03b_absolute_difference_patch.sql, commit a77246f36cc08a022e03ee1df74f4c5caa8e95a7: parche incremental candidato, guarda firma/privilegios y comprueba regla antigua/nueva. No aplicado.
- scripts/test_catalog_offer_r03b_sql.sql, commit 69035afd6ce3eb4adb6a2feb94dbb725c74d0f2a: ensayo sintético con rollback para clúster PostgreSQL 15+ local vacío, opt-in explícito, permisos, deduplicación entre lotes y atomicidad. No ejecutado: no hay PostgreSQL local ni rama de pruebas Supabase existente; no se creó infraestructura de pago. No usarlo en producción.
- El XLSX/PDF original no está disponible en este entorno; la verificación de los datos reales fue sobre registros persistidos, no una nueva auditoría del documento. No se publicaron datos, hashes de documentos, identificadores de usuarios ni referencias comerciales.

## Próxima fase R04
Se puede avanzar en paralelo, sin habilitar estimaciones todavía: clasificación tipada, categorías, atributos y filtros de comparabilidad, separando compras reales de ofertas. Revisar candidatos R02 y catálogo maestro de iluminación, definir revisión de unidad/condiciones, no inferir equivalencias ni fabricantes. Mantener estimate_ready=0 hasta aprobación. Antes de importar nuevos lotes, probar parche incremental, escrituras nuevas, deduplicación cruzada y concurrente/rollback en entorno aislado, y validar documentos de origen. No recrear las tablas existentes, no repetir carga inicial.
No modificar main ni publicar la interfaz automáticamente.
