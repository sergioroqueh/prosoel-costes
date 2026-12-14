# Catálogo para presupuestar — R01: diseño y auditoría
Fecha: 2026-12-14. Base: 6528b7387d1343693558a70c075fff559fabd475.
Estado: auditoría de solo lectura y diseño; sin migraciones, sin interfaz nueva, sin importación ni publicación de datos.

## Arquitectura comprobada
- La fuente de costes es `public.order_lines_effective`, con `usable_for_prices` y precio neto positivo; respeta correcciones y exclusiones. Nunca consultar el precio original como sustituto silencioso.
- `commercial_items` identifica variantes comerciales por proveedor; no equivale a fabricante + referencia. No unir referencias desnudas entre proveedores.
- `materials` tiene campos de familia, categoría, subcategoría y atributos JSONB; la existencia de la tabla no acredita contenido ni equivalencias.
- `private.review_guess_family` y `normalization_review_groups` sirven de señales iniciales, no de equivalencia ni aprobación.
- `commercial_item_search_profiles` ofrece enriquecimiento; usar solamente evidencia verificada.
- `order_supplier_offer_references` almacena referencias de ofertas vinculadas a pedidos, no ofertas de mercado con precios: mantener ambas capas independientes.
- La interfaz estática llama RPC de Supabase; las herramientas piloto aplican autorización de servidor. Reutilizar el patrón de acceso piloto, no confiar en ocultar el menú.

## Modelo propuesto (no desplegado)
1. Capa de clasificación vinculada a commercial_item_id o identificador externo; familia/subfamilia, atributos tipados, unidad/base comercial, origen de cada atributo, versión del clasificador, estado candidato/revisado/conflictivo, revisión y evidencia.
2. Observaciones de ofertas de proveedor independientes de órdenes; identidad proveedor + marca normalizada + referencia exacta + variante/unidad, fecha de emisión, número y línea, neto, RAEE separado, moneda, validez, cantidades mínimas, condición comercial, documento/hash y localizador. Importación de staging con vista previa y confirmación; duplicados exactos idempotentes, cambios conflictivos a revisión; nunca sobrescribir una fecha anterior ni borrar histórico.
3. Identidad de fabricante verificable y opcional; fabricante desconocido se muestra como desconocido, nunca como proveedor. No unir por referencia sola.
4. Presupuesto histórico como fuente separada, con alcance suministro / suministro e instalación / desconocido y restricciones de uso. No incluirlo en estimación de material cuando alcance no sea comparable.
5. Vista/RPC de estimación privada del piloto, con rango, mediana, muestra, fecha, unidad, fuente y evidencia. Una observación reciente por artículo y fuente comparable; no ponderar por repeticiones de compra. Separar rangos de compra y oferta. No extrapolar por potencia. Precio caducado o cantidad no compatible: solo histórico advertido, fuera del rango predeterminado. Sin evidencia, no estimar. Una sola referencia: mostrar precio individual, no rango de mercado.
6. Control de acceso en base de datos, RLS y grants explícitos; sin información comercial en repo público, JS estático, fixtures, logs o artefactos CI. Solo datos sintéticos en tests.

## Taxonomía inicial
- Iluminación: downlight, panel, pantalla estanca, campana, proyector, emergencia, tira LED, accesorio; potencia W, flujo lm, IP, montaje, CCT, UGR, autonomía/autotest cuando proceda.
- Aparamenta: magnetotérmico, diferencial, combinado, fusible, sobretensiones, contactor; polos, intensidad, curva, kA, sensibilidad, tipo. No confundir 1P+N y 2P.
- Cables: tipo, conductores, sección mm², PE, color, CPR y unidad €/m validada. No asumir unidad a partir de cabecera genérica.
- Canalizaciones: tipo, diámetro, resistencia mecánica, dimensiones y material; diferenciar tubos, accesorios y bandejas.
- Otras: mecanismos, envolventes, telecomunicaciones, tierra, fijaciones, PCI, fotovoltaica. Sin clasificar es válido.

## R02: aceptación
- Ejecutar un clasificador determinista versionado sin modificar histórico, con resultados desglosados por familia, estado y conflictos.
- Extraer atributos con evidencia; negaciones y accesorios prevalecen frente a coincidencias genéricas; no adivinar marca, unidad, potencia o equivalencia. Revisar casos ambiguos.
- Comparar resultados con la clasificación existente; cobertura no equivale a precisión. Validar muestra estratificada, contar errores y documentar exclusiones.
- Pruebas sintéticas: 5 W/50 W, 1P+N/2P, 30 mA/300 mA, tubo 20/25 mm, 3G2,5/3x2,5, bobina/metro, accesorio/luminaria, oferta reciente vs antigua, fecha empatada con condiciones distintas, oferta caducada, RAEE, descuento, sin fabricante.
- Ninguna escritura en producción hasta validar la migración y el acceso del piloto; no fusionar main automáticamente.

## Consultas de auditoría reproducibles (solo lectura, ejecución administrativa)
```sql
select count(*) orders from public.orders;
select count(*) lines from public.order_lines;
select count(*) eligible, count(distinct commercial_item_id) commercial_items
from public.order_lines_effective
where usable_for_prices and net_unit_price > 0;
with x as (
  select commercial_item_id, private.review_guess_family(description_original) family
  from public.order_lines_effective
  where usable_for_prices and net_unit_price > 0 and commercial_item_id is not null
), g as (
  select commercial_item_id,
    case when count(distinct family)=1 then min(family) else 'mixta' end family,
    count(*) lines
  from x group by commercial_item_id
)
select family, count(*) articles, sum(lines) lines from g group by family order by articles desc;
```
Resultados comerciales y ficheros originales permanecen fuera del repositorio.
