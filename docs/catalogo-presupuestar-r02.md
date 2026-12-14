# Catálogo para presupuestar — R02
Estado: clasificador candidato v0.2.1, auditoría de solo lectura ejecutada en PostgreSQL. No desplegado.
Base R01: 6760cde1eff95626d4aeada26533625e406c2f2a.
Motor: scripts/catalogo_presupuestar_r02_audit.sql, commit 93d573e57a2e2790930cb28335dbdd20861370c8.

## Validación
- 36/36 fixtures sintéticos superados en PostgreSQL real; comprobada identidad textual entre el CTE de fixtures y el CTE de auditoría.
- Auditoría agregada sobre todas las variantes comerciales con precio positivo y usable_for_prices, usando descripciones efectivas distintas; conflicto conservador por diferencias entre firmas de atributos o categorías.
- Inspección inicial de 56 descripciones (8 por grupo de muestra, incluidos no clasificados), seguida de ajustes y una segunda muestra determinista de 20 candidatos de cuatro familias piloto. No es una estimación estadística de precisión.
- Mejoras: accesorios de bandeja, relés frente a contactores, inspecciones, RZ1-K AS/AS+, colores, autonomía, dimensiones, conjuntos de tubo y accesorio, múltiples valores de corte.
- Los resultados detallados de producción permanecen en la consulta privada; no se guardan precios, referencias, nombres de obra ni exportaciones en GitHub.

## Límites
- Prioridad de reglas heurística: la clasificación es provisional, no acredita equivalencia. Las marcas son menciones literales, no fabricante confirmado. Los atributos extraídos son tokens, aún no tipados ni normalizados para precios. Las unidades son pistas, no una base de precio validada; no se calculan rangos.
- No se ha revisado el catálogo completo manualmente; faltan atributos como montaje, resistencia, material, CPR, autotest, poder de corte por norma, y otras subfamilias.
- Los estados candidato/parcial/conflicto/sin_clasificar/excluido no autorizan la inclusión automática en estimaciones.
- Falta comparar referencia contra descripción con la lógica normalizadora existente y registrar evidencia por atributo. No se toca la tabla materials.
- No se ha creado ninguna tabla, migración, RPC, interfaz ni importado ofertas. No se modifica main.

## R03
Preparar staging de ofertas independiente de pedidos, importar banco ON-ELEC desde archivo privado con previsualización, unidad y RAEE explícitos, condiciones por volumen y validez, detección de duplicados/conflictos, trazabilidad y aislamiento de RLS para piloto. Pruebas de descuento, fechas, caducidad, cantidades y deduplicación se ejecutarán con fixtures sintéticos antes de cargar datos reales. Antes de R04, revisar clasificación técnica y filtros de comparabilidad, incorporar catálogo de iluminación como fuente de atributos sin mezclar precios instalados con compras.
