-- R02 candidate v0.2.1; read-only PostgreSQL audit. No DDL or writes.
-- Rules are heuristic signals, not approved identity or price equivalence.
-- Text attributes and package hints must be verified before estimating. 
-- Synthetic fixtures first; live aggregates second. No business rows are exported.
with input(id,description,expected_family,expected_subcategory,expected_attrs,expected_state) as (values (1,'DOWNLIGHT LED 5W 4000K IP44 EMPOTRADO','iluminacion','downlight','{"power_w":"5","cct_k":"4000","ip":"44"}'::jsonb,'candidato'),
(2,'DOWNLIGHT LED 50W','iluminacion','downlight','{"power_w":"50"}'::jsonb,'candidato'),
(3,'DOWNLIGHT LED 5W/10W','iluminacion','downlight','{}'::jsonb,'conflicto'),
(4,'LAMPARA LED 1.8-20W','iluminacion','lampara','{}'::jsonb,'conflicto'),
(5,'ARO PARA DOWNLIGHT LED 5W','iluminacion','accesorio','{}'::jsonb,'parcial'),
(6,'LUMINARIA DE EMERGENCIA 150LM 1H','iluminacion','emergencia','{"lumens":"150"}'::jsonb,'candidato'),
(7,'MAGNETOTERMICO 1P+N 16A CURVA C 6KA','aparamenta','magnetotermico','{"poles":"1P+N","current_a":"16","curve":"C","breaking_ka":"6"}'::jsonb,'candidato'),
(8,'MAGNETOTERMICO 2P 16A CURVA C 6KA','aparamenta','magnetotermico','{"poles":"2P"}'::jsonb,'candidato'),
(9,'DIFERENCIAL 2P 40A 30MA TIPO A','aparamenta','diferencial','{"sensitivity_ma":"30","rcd_type":"A"}'::jsonb,'candidato'),
(10,'DIFERENCIAL 2P 40A 300MA TIPO AC','aparamenta','diferencial','{"sensitivity_ma":"300","rcd_type":"AC"}'::jsonb,'candidato'),
(11,'MAGNETOTERMICO 4P 25A 6000A 10KA','aparamenta','magnetotermico','{"current_a":"25","breaking_ka":"10"}'::jsonb,'conflicto'),
(12,'INTERRUPTOR AUTOMATICO RESI9 ID 2P 40A 30MA','aparamenta','diferencial','{"sensitivity_ma":"30"}'::jsonb,'candidato'),
(13,'RCBO 2P 16A 30MA','aparamenta','combinado','{"current_a":"16"}'::jsonb,'candidato'),
(14,'RZ1-K 3G2,5','cables','energia','{"conductors_section":"3G2.5"}'::jsonb,'candidato'),
(15,'RZ1-K 3X2,5','cables','energia','{"conductors_section":"3X2.5"}'::jsonb,'candidato'),
(16,'H07Z1-K 3X10+1,5','cables','energia','{}'::jsonb,'conflicto'),
(17,'MTS. CABLE H07Z1-K 2,5MM2 ROLLO','cables','energia','{"section_mm2":"2.5"}'::jsonb,'candidato'),
(18,'TUBO CORRUGADO DN20 320N','canalizaciones','tubo_corrugado','{"diameter_mm":"20","resistance_n":"320"}'::jsonb,'candidato'),
(19,'TUBO CORRUGADO DN25 320N','canalizaciones','tubo_corrugado','{"diameter_mm":"25"}'::jsonb,'candidato'),
(20,'CAJA MECANISMO ENTRADAS PARA TUBO DIAMETRO 20','envolventes_cajas','caja','{}'::jsonb,'candidato'),
(21,'TAPA BANDEJA 200MM','canalizaciones','accesorio','{}'::jsonb,'parcial'),
(22,'CABLE COBRE DESNUDO 35MM','puesta_tierra','tierra','{}'::jsonb,'candidato'),
(23,'REPARTIDOR MODULAR 4P 100A','aparamenta','distribucion','{"current_a":"100"}'::jsonb,'candidato'),
(24,'CONECTOR RJ45 CAT6 HEMBRA','telecomunicaciones','conectividad','{}'::jsonb,'candidato'),
(25,'LEGALIZACION INSTALACION ELECTRICA','servicios','servicio','{}'::jsonb,'excluido'),
(26,'REFERENCIA DESCONOCIDA','sin_clasificar','sin_clasificar','{}'::jsonb,'sin_clasificar'),
(27,'RELE ENCHUFABLE 8A','aparamenta','rele','{"current_a":"8"}'::jsonb,'candidato'),
(28,'TABIQUE SEPARADOR METATRAY 60','canalizaciones','accesorio','{}'::jsonb,'parcial'),
(29,'PIE PLASTICO PARA SOPORTE DE BANDEJA','canalizaciones','accesorio','{}'::jsonb,'parcial'),
(30,'INSP. PERIODICA LOCAL','servicios','servicio','{}'::jsonb,'excluido'),
(31,'RZ1-K (AS+) 1X95 NEGRO','cables','energia','{"cable_grade":"AS+","cable_color":"NEGRO"}'::jsonb,'candidato'),
(32,'RZ1-K (AS) 1X95 AZUL','cables','energia','{"cable_grade":"AS","cable_color":"AZUL"}'::jsonb,'candidato'),
(33,'TUBO RIGIDO DN25 + MANGUITO DN25','canalizaciones','tubo_rigido','{"diameter_mm":"25"}'::jsonb,'conflicto'),
(34,'PANEL LED 24W 595X295MM','iluminacion','panel','{"dimensions_token":"595X295"}'::jsonb,'candidato'),
(35,'LUMINARIA DE EMERGENCIA 150LM 1H','iluminacion','emergencia','{"autonomy_h":"1"}'::jsonb,'candidato'),
(36,'REGLETA CONEX.12P','aparamenta','distribucion','{}'::jsonb,'candidato')),
rules(priority,family,subcategory,pattern) as (values (1,'servicios','servicio','(?:\mINSP[.]|\m(INSPECCION|LEGALIZACION|MANO DE OBRA|PORTES|TRANSPORTE|ALQUILER|DESPLAZAMIENTO|CERTIFICACION)\M)'),
(2,'puesta_tierra','tierra','\m(COBRE DESNUDO|PICA DE TIERRA|SECCIONAMIENTO TIERRA|PUESTA A TIERRA|RED EQUIPOTENCIAL)\M'),
(3,'envolventes_cajas','caja','^(CAJA|ARMARIO|ENVOLVENTE|COFRET|CUADRO ELECTRICO|CENTRALIZACION|CGP|CPM)\M'),
(4,'fotovoltaica','fotovoltaica','\m(FOTOVOLTAIC[OA]S?|INVERSOR SOLAR|MODULO SOLAR)\M'),
(5,'pci','pci','\m(DETECTOR DE HUMO|DETECTOR OPTICO DE HUMO|CENTRAL DE INCENDIOS|PULSADOR DE INCENDIOS|SIRENA DE INCENDIOS|BIE|EXTINTOR)\M'),
(6,'canalizaciones','accesorio','^(TAPA|CURVA|CODO|MANGUITO|UNION|DERIVACION|REDUCCION|SOPORTE|GRAPA|TABIQUE SEPARADOR|PIE PLASTICO|SEPARADOR)\M.*\m(TUBO|BANDEJA|AISCAN|PVC|CANAL[EA]TA|METATRAY|REJIBAND)\M'),
(7,'iluminacion','accesorio','^(ARO|MARCO|KIT|DRIVER|FUENTE|ALIMENTADOR|CONECTOR|PERFIL|SOPORTE|DIFUSOR|TAPA|CLIP|MANDO|ACCESORIO|REPUESTO)\M.*\m(LED|DOWNLIGHT|PANEL|LUMINARIA|EMERGENCIA|TIRA|NEON)\M'),
(8,'aparamenta','accesorio','^(BOBINA|BLOQUE|CONTACTO AUXILIAR|ACCESORIO|PEINE|KIT|TAPA|MANDO)\M.*\m(MAGNETOTERMICO|DIFERENCIAL|CONTACTOR|INTERRUPTOR|IC60|ACTI9|RESI9)\M'),
(9,'mecanismos','accesorio','^(TECLA|MARCO|TAPA|EMBELLECEDOR|BASTIDOR)\M'),
(10,'telecomunicaciones','conectividad','\m(RJ45|SC/APC|LATIGUILLO|CABLE HDMI|CABLE UTP|CABLE FTP|CABLE COAXIAL|FIBRA OPTICA|CAT[ -]?[567][AE]?)\M'),
(11,'iluminacion','emergencia','\m(LUMINARIA(S)? (DE )?EMERGENCIA(S)?|EMERGENCIA(S)? LED|LUM[.]? EMERGENCIA)\M'),
(12,'iluminacion','downlight','\m(DOWNLIGHTS?|DOWN LIGHT)\M'),
(13,'iluminacion','panel','\m(PANEL(ES)? (SLIM|LED|BASIC|TOLEDO|BACKLIGHT)|PANEL LED|PANEL RETROILUMINADO|PANEL DE LED)\M'),
(14,'iluminacion','pantalla_estanca','\m(PANTALLA(S)? ESTANCA(S)?|LUMINARIA(S)? ESTANCA(S)?|LUM[.]? RODA BASIC)\M'),
(15,'iluminacion','campana','(?:\m(CAMPANA(S)? (INDUSTRIAL(ES)?|UFO|LED|ARGON|ODEON|ORIGIN))\M|^CAMPANA\M.*[0-9]\s*W\M.*[0-9]\s*LM\M)'),
(16,'iluminacion','proyector','\m(PROYECTOR(ES)?|FOCO LED)\M'),
(17,'iluminacion','tira_led','\m(TIRA(S)? LED|STRIP LED|NEON LED)\M'),
(18,'iluminacion','vial','\m(FAROLA|LUMINARIA VIAL|LUMINARIA DE VIA PUBLICA)\M'),
(19,'iluminacion','lampara','\m(LAMPARA(S)?|BOMBILLA(S)?|TUBO LED)\M'),
(20,'iluminacion','plafon_aplique','\m(PLAFON(ES)?|APLIQUE(S)?)\M'),
(21,'iluminacion','otra','\m(LUMINARIA(S)?|PANTALLA LED|LUM[.]? LED)\M'),
(22,'aparamenta','combinado','\m(MAGNETOTERMICO DIFERENCIAL|DIFERENCIAL MAGNETOTERMICO|RCBO|COMBI SPU|INTERRUPTOR COMBINADO)\M'),
(23,'aparamenta','diferencial','\m(DIFERENCIAL|RESI9 ID|INTERRUPTOR ID)\M'),
(24,'aparamenta','magnetotermico','\m(MAGNETOTERMICO|PIA|INTERRUPTOR AUTOMATICO|AUTOMATICO|IC60N|IC60H|IK60N)\M'),
(25,'aparamenta','sobretensiones','\m(SOBRETENSION(ES)?|LIMITADOR DE SOBRETENSIONES)\M'),
(26,'aparamenta','fusible','\m(FUSIBLE(S)?|CORTACIRCUITO(S)?)\M'),
(27,'aparamenta','contactor','\mCONTACTOR(ES)?\M'),(27,'aparamenta','rele','\mRELE(S)?\M'),(27,'aparamenta','guardamotor','\mGUARDAMOTOR(ES)?\M'),(27,'aparamenta','disyuntor','\mDISYUNTOR(ES)?\M'),
(28,'aparamenta','distribucion','(?:\mREGLETA CONEX[.]|\m(REPARTIDOR MODULAR|REPARTIDOR LINERGY|BORNA(S)?|REGLETA(S)? DE CONEXION)\M)'),
(29,'cables','energia','\m(H07Z1[- ]?K|H07V[- ]?K|RZ1[- ]?K|SZ1[- ]?K|RV[- ]?K|ES07Z1[- ]?K)(?=[^A-Z]|$)'),
(30,'cables','otro','\m(CABLE FLEXIBLE|CABLE PARALELO|MANGUERA ELECTRICA|CONDUCTOR ELECTRICO|HILO FLEXIBLE)\M'),
(31,'canalizaciones','tubo_corrugado','\m(TUBO (CORRUGADO|FORROPLAST)|CORRUGADO|FORROPLAST)\M'),
(32,'canalizaciones','tubo_rigido','\m(TUBO (RIGIDO|BLINDADO)|TUBO AISCAN[- ]B|TUBO RLH|TUBO RL)\M'),
(33,'canalizaciones','tubo','^TUBO\M'),
(34,'canalizaciones','bandeja','\m(BANDEJA(S)?|METATRAY)\M'),
(35,'canalizaciones','canaleta','\m(CANALETA(S)?|CANAL DE INSTALACION)\M'),
(36,'mecanismos','enchufe','\m(SCHUKO|ENCHUFE(S)?|BASE DE CORRIENTE|CLAVIJA)\M'),
(37,'mecanismos','maniobra','\m(CONMUTADOR|CRUZAMIENTO|PULSADOR|INTERRUPTOR PULSANTE|INTERRUPTOR UNIPOLAR|INTERRUPTOR BIPOLAR|MECANISMO)\M'),
(38,'telecomunicaciones','portero','\m(VIDEOPORTERO|PORTERO ELECTRONICO|MONITOR DUOX|TELEFONILLO)\M'),
(39,'telecomunicaciones','tv','\m(ANTENA|REPARTIDOR|MEZCLADOR|TOMA TV|BASE TV|AMPLIFICADOR TV|SPLITTER|RACK)\M'),
(40,'envolventes_cajas','caja','\m(ARMARIO|ENVOLVENTE|CAJA|COFRET|ARQUETA|CGP|CPM)\M'),
(41,'fijaciones','fijacion','^(BRIDA|ABRAZADERA|TORNILLO|GRAPA|TACO|FIJACION|PACK.*TORNILLO)\M')),
normalized as (
 select *, regexp_replace(translate(upper(coalesce(description,'')), 'ÁÉÍÓÚÜÑ×²–—','AEIOUUNX2--'),'[[:space:]]+',' ','g') as t from input
),
classified as (
 select n.*,coalesce(r.family,'sin_clasificar') family,coalesce(r.subcategory,'sin_clasificar') subcategory
 from normalized n left join lateral (select family,subcategory from rules where n.t ~ pattern order by priority,family,subcategory limit 1) r on true
),
extracted as (select *,case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*W\M','g') m  order by 1) else array[]::text[] end as power_w,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*(?:LM|LUMENES)\M','g') m  order by 1) else array[]::text[] end as lumens,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([2-7][0-9]{3})\s*K\M','g') m  order by 1) else array[]::text[] end as cct_k,
case when family in ('iluminacion','envolventes_cajas','aparamenta') then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mIP\s*([0-6][0-9])\M','g') m  order by 1) else array[]::text[] end as ip,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*A\M','g') m where replace(m[1],',','.')::numeric<=2500 order by 1) else array[]::text[] end as current_a,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(1P\s*\+\s*N|3P\s*\+\s*N|[1-4]\s*P)(?!\s*\+)\M','g') m  order by 1) else array[]::text[] end as poles,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*MA\M','g') m  order by 1) else array[]::text[] end as sensitivity_ma,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*KA\M','g') m  order by 1) else array[]::text[] end as breaking_ka,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mCURVA\s*([BCD])\M','g') m  order by 1) else array[]::text[] end as curve,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mTIPO\s*(AC|A|F|B)\M','g') m  order by 1) else array[]::text[] end as rcd_type,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(H07Z1[- ]?K|H07V[- ]?K|RZ1[- ]?K|SZ1[- ]?K|RV[- ]?K|ES07Z1[- ]?K)(?=[^A-Z]|$)','g') m  order by 1) else array[]::text[] end as cable_type,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([1-9][0-9]?\s*[XG]\s*[0-9]+(?:[.,][0-9]+)?)(?![0-9.,])','g') m  order by 1) else array[]::text[] end as conductors_section,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*MM(?:2|²)\M','g') m  order by 1) else array[]::text[] end as section_mm2,
case when family='canalizaciones' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?:\m(?:DIAMETRO|DN|D[.]|M-)|[Ø⌀])\s*([0-9]+(?:[.,][0-9]+)?)(?![0-9.,])','g') m  order by 1) else array[]::text[] end as diameter_mm,
case when family='canalizaciones' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+)\s*N\M','g') m  order by 1) else array[]::text[] end as resistance_n,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(EMPOTRADO|EMPOTRABLE|SUPERFICIE|SUSPENDIDO)\M','g') m  order by 1) else array[]::text[] end as mounting,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\((AS\+?)\)','g') m order by 1) else array[]::text[] end as cable_grade,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(AMARILLO[/ -]+VERDE|VERDE[/ -]+AMARILLO|AZUL|NEGRO|GRIS|MARRON|ROJO|BLANCO)\M','g') m order by 1) else array[]::text[] end as cable_color,
case when subcategory='emergencia' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*H\M','g') m order by 1) else array[]::text[] end as autonomy_h,
case when subcategory in ('panel','bandeja') then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([0-9]{2,4}\s*X\s*[0-9]{2,4})(?![0-9])','g') m order by 1) else array[]::text[] end as dimensions_token,
case when true then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(SCHNEIDER|LEGRAND|ABB|HAGER|SIEMENS|FOSNOVA|DISANO|AERLUX|ZEMPER|NORMALUX|ILUMINIA|LDVLIGHTING|LEDVANCE|PHILIPS|PRYSMIAN|MIGUELEZ|TOP CABLE|AISCAN|FAMATEL|SOLERA|JUNG|SIMON|NIESSEN|FERMAX|GOLMAR|TELEVES)\M','g') m  order by 1) else array[]::text[] end as brand_text from classified),
attributes as (
 select e.*,a.attrs,a.conflicts,
 case when t ~ '^\s*(MTS[.]|METROS?\M)' then 'm'
 when t ~ '^\s*(KGS[.]|KG\M)' then 'kg'
 when t ~ '\m(ROLLO|BOBINA|PACK|CAJA COMPLETA|PAQUETE)\M' then 'embalaje_mencionado'
 else 'desconocida' end as unit_hint,
 case when family='iluminacion' and t ~ '[0-9]+[.,]?[0-9]*\s*[-/]\s*[0-9]+[.,]?[0-9]*\s*W\M' then true
 when family='cables' and t ~ '[0-9]\s*\+\s*[0-9]' then true
 when family='aparamenta' and t ~ '\m(MAGNETOTERMICO|AUTOMATICO)\M' and t ~ '\mDIFERENCIAL\M' and subcategory<>'combinado' then true
 when family='aparamenta' and t ~ '(?<![0-9])[3-9][0-9]{3}\s*A\M' and t ~ '[0-9]\s*KA\M' then true
 when family='canalizaciones' and subcategory in ('tubo_corrugado','tubo_rigido','tubo') and t ~ '\+\s*(MANGUITO|ACCESORIO|CURVA|CODO)\M' then true
 else false end as ambiguity
 from extracted e cross join lateral (
 select coalesce(jsonb_object_agg(k,to_jsonb(v[1])) filter(where cardinality(v)=1),'{}'::jsonb) attrs,
 coalesce(array_agg(k order by k) filter(where cardinality(v)>1),array[]::text[]) conflicts
 from (values ('power_w',power_w),('lumens',lumens),('cct_k',cct_k),('ip',ip),('current_a',current_a),('poles',poles),('sensitivity_ma',sensitivity_ma),('breaking_ka',breaking_ka),('curve',curve),('rcd_type',rcd_type),('cable_type',cable_type),('conductors_section',conductors_section),('section_mm2',section_mm2),('diameter_mm',diameter_mm),('resistance_n',resistance_n),('mounting',mounting),('cable_grade',cable_grade),('cable_color',cable_color),('autonomy_h',autonomy_h),('dimensions_token',dimensions_token),('brand_text',brand_text)) z(k,v)
 ) a
),
result as (
 select *,case when family='sin_clasificar' then 'sin_clasificar'
 when family='servicios' then 'excluido'
 when cardinality(conflicts)>0 or ambiguity then 'conflicto'
 when subcategory in ('accesorio','otra','otro','tubo') then 'parcial'
 when subcategory='downlight' and not (attrs ? 'power_w') then 'parcial'
 when subcategory='emergencia' and not (attrs ? 'lumens') then 'parcial'
 when subcategory in ('magnetotermico','diferencial','combinado') and not (attrs ? 'poles' and attrs ? 'current_a') then 'parcial'
 when subcategory in ('diferencial','combinado') and not (attrs ? 'sensitivity_ma') then 'parcial'
 when subcategory='energia' and not (attrs ? 'conductors_section' or attrs ? 'section_mm2') then 'parcial'
 when subcategory in ('tubo_corrugado','tubo_rigido') and not (attrs ? 'diameter_mm') then 'parcial'
 else 'candidato' end as state
 from attributes
)
select count(*) cases,count(*) filter(where family=expected_family and subcategory=expected_subcategory and attrs @> expected_attrs and state=expected_state and (case when id=17 then unit_hint='m' else true end)) passed,coalesce(jsonb_agg(jsonb_build_object('id',id,'expected',expected_state,'actual',state,'family',family,'subcategory',subcategory,'attrs',attrs)) filter(where not(family=expected_family and subcategory=expected_subcategory and attrs @> expected_attrs and state=expected_state and (case when id=17 then unit_hint='m' else true end))),'[]'::jsonb) failures from result;

with input as (select distinct commercial_item_id as id,description_original as description from public.order_lines_effective where usable_for_prices and net_unit_price>0 and commercial_item_id is not null),
rules(priority,family,subcategory,pattern) as (values (1,'servicios','servicio','(?:\mINSP[.]|\m(INSPECCION|LEGALIZACION|MANO DE OBRA|PORTES|TRANSPORTE|ALQUILER|DESPLAZAMIENTO|CERTIFICACION)\M)'),
(2,'puesta_tierra','tierra','\m(COBRE DESNUDO|PICA DE TIERRA|SECCIONAMIENTO TIERRA|PUESTA A TIERRA|RED EQUIPOTENCIAL)\M'),
(3,'envolventes_cajas','caja','^(CAJA|ARMARIO|ENVOLVENTE|COFRET|CUADRO ELECTRICO|CENTRALIZACION|CGP|CPM)\M'),
(4,'fotovoltaica','fotovoltaica','\m(FOTOVOLTAIC[OA]S?|INVERSOR SOLAR|MODULO SOLAR)\M'),
(5,'pci','pci','\m(DETECTOR DE HUMO|DETECTOR OPTICO DE HUMO|CENTRAL DE INCENDIOS|PULSADOR DE INCENDIOS|SIRENA DE INCENDIOS|BIE|EXTINTOR)\M'),
(6,'canalizaciones','accesorio','^(TAPA|CURVA|CODO|MANGUITO|UNION|DERIVACION|REDUCCION|SOPORTE|GRAPA|TABIQUE SEPARADOR|PIE PLASTICO|SEPARADOR)\M.*\m(TUBO|BANDEJA|AISCAN|PVC|CANAL[EA]TA|METATRAY|REJIBAND)\M'),
(7,'iluminacion','accesorio','^(ARO|MARCO|KIT|DRIVER|FUENTE|ALIMENTADOR|CONECTOR|PERFIL|SOPORTE|DIFUSOR|TAPA|CLIP|MANDO|ACCESORIO|REPUESTO)\M.*\m(LED|DOWNLIGHT|PANEL|LUMINARIA|EMERGENCIA|TIRA|NEON)\M'),
(8,'aparamenta','accesorio','^(BOBINA|BLOQUE|CONTACTO AUXILIAR|ACCESORIO|PEINE|KIT|TAPA|MANDO)\M.*\m(MAGNETOTERMICO|DIFERENCIAL|CONTACTOR|INTERRUPTOR|IC60|ACTI9|RESI9)\M'),
(9,'mecanismos','accesorio','^(TECLA|MARCO|TAPA|EMBELLECEDOR|BASTIDOR)\M'),
(10,'telecomunicaciones','conectividad','\m(RJ45|SC/APC|LATIGUILLO|CABLE HDMI|CABLE UTP|CABLE FTP|CABLE COAXIAL|FIBRA OPTICA|CAT[ -]?[567][AE]?)\M'),
(11,'iluminacion','emergencia','\m(LUMINARIA(S)? (DE )?EMERGENCIA(S)?|EMERGENCIA(S)? LED|LUM[.]? EMERGENCIA)\M'),
(12,'iluminacion','downlight','\m(DOWNLIGHTS?|DOWN LIGHT)\M'),
(13,'iluminacion','panel','\m(PANEL(ES)? (SLIM|LED|BASIC|TOLEDO|BACKLIGHT)|PANEL LED|PANEL RETROILUMINADO|PANEL DE LED)\M'),
(14,'iluminacion','pantalla_estanca','\m(PANTALLA(S)? ESTANCA(S)?|LUMINARIA(S)? ESTANCA(S)?|LUM[.]? RODA BASIC)\M'),
(15,'iluminacion','campana','(?:\m(CAMPANA(S)? (INDUSTRIAL(ES)?|UFO|LED|ARGON|ODEON|ORIGIN))\M|^CAMPANA\M.*[0-9]\s*W\M.*[0-9]\s*LM\M)'),
(16,'iluminacion','proyector','\m(PROYECTOR(ES)?|FOCO LED)\M'),
(17,'iluminacion','tira_led','\m(TIRA(S)? LED|STRIP LED|NEON LED)\M'),
(18,'iluminacion','vial','\m(FAROLA|LUMINARIA VIAL|LUMINARIA DE VIA PUBLICA)\M'),
(19,'iluminacion','lampara','\m(LAMPARA(S)?|BOMBILLA(S)?|TUBO LED)\M'),
(20,'iluminacion','plafon_aplique','\m(PLAFON(ES)?|APLIQUE(S)?)\M'),
(21,'iluminacion','otra','\m(LUMINARIA(S)?|PANTALLA LED|LUM[.]? LED)\M'),
(22,'aparamenta','combinado','\m(MAGNETOTERMICO DIFERENCIAL|DIFERENCIAL MAGNETOTERMICO|RCBO|COMBI SPU|INTERRUPTOR COMBINADO)\M'),
(23,'aparamenta','diferencial','\m(DIFERENCIAL|RESI9 ID|INTERRUPTOR ID)\M'),
(24,'aparamenta','magnetotermico','\m(MAGNETOTERMICO|PIA|INTERRUPTOR AUTOMATICO|AUTOMATICO|IC60N|IC60H|IK60N)\M'),
(25,'aparamenta','sobretensiones','\m(SOBRETENSION(ES)?|LIMITADOR DE SOBRETENSIONES)\M'),
(26,'aparamenta','fusible','\m(FUSIBLE(S)?|CORTACIRCUITO(S)?)\M'),
(27,'aparamenta','contactor','\mCONTACTOR(ES)?\M'),(27,'aparamenta','rele','\mRELE(S)?\M'),(27,'aparamenta','guardamotor','\mGUARDAMOTOR(ES)?\M'),(27,'aparamenta','disyuntor','\mDISYUNTOR(ES)?\M'),
(28,'aparamenta','distribucion','(?:\mREGLETA CONEX[.]|\m(REPARTIDOR MODULAR|REPARTIDOR LINERGY|BORNA(S)?|REGLETA(S)? DE CONEXION)\M)'),
(29,'cables','energia','\m(H07Z1[- ]?K|H07V[- ]?K|RZ1[- ]?K|SZ1[- ]?K|RV[- ]?K|ES07Z1[- ]?K)(?=[^A-Z]|$)'),
(30,'cables','otro','\m(CABLE FLEXIBLE|CABLE PARALELO|MANGUERA ELECTRICA|CONDUCTOR ELECTRICO|HILO FLEXIBLE)\M'),
(31,'canalizaciones','tubo_corrugado','\m(TUBO (CORRUGADO|FORROPLAST)|CORRUGADO|FORROPLAST)\M'),
(32,'canalizaciones','tubo_rigido','\m(TUBO (RIGIDO|BLINDADO)|TUBO AISCAN[- ]B|TUBO RLH|TUBO RL)\M'),
(33,'canalizaciones','tubo','^TUBO\M'),
(34,'canalizaciones','bandeja','\m(BANDEJA(S)?|METATRAY)\M'),
(35,'canalizaciones','canaleta','\m(CANALETA(S)?|CANAL DE INSTALACION)\M'),
(36,'mecanismos','enchufe','\m(SCHUKO|ENCHUFE(S)?|BASE DE CORRIENTE|CLAVIJA)\M'),
(37,'mecanismos','maniobra','\m(CONMUTADOR|CRUZAMIENTO|PULSADOR|INTERRUPTOR PULSANTE|INTERRUPTOR UNIPOLAR|INTERRUPTOR BIPOLAR|MECANISMO)\M'),
(38,'telecomunicaciones','portero','\m(VIDEOPORTERO|PORTERO ELECTRONICO|MONITOR DUOX|TELEFONILLO)\M'),
(39,'telecomunicaciones','tv','\m(ANTENA|REPARTIDOR|MEZCLADOR|TOMA TV|BASE TV|AMPLIFICADOR TV|SPLITTER|RACK)\M'),
(40,'envolventes_cajas','caja','\m(ARMARIO|ENVOLVENTE|CAJA|COFRET|ARQUETA|CGP|CPM)\M'),
(41,'fijaciones','fijacion','^(BRIDA|ABRAZADERA|TORNILLO|GRAPA|TACO|FIJACION|PACK.*TORNILLO)\M')),
normalized as (
 select *, regexp_replace(translate(upper(coalesce(description,'')), 'ÁÉÍÓÚÜÑ×²–—','AEIOUUNX2--'),'[[:space:]]+',' ','g') as t from input
),
classified as (
 select n.*,coalesce(r.family,'sin_clasificar') family,coalesce(r.subcategory,'sin_clasificar') subcategory
 from normalized n left join lateral (select family,subcategory from rules where n.t ~ pattern order by priority,family,subcategory limit 1) r on true
),
extracted as (select *,case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*W\M','g') m  order by 1) else array[]::text[] end as power_w,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*(?:LM|LUMENES)\M','g') m  order by 1) else array[]::text[] end as lumens,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([2-7][0-9]{3})\s*K\M','g') m  order by 1) else array[]::text[] end as cct_k,
case when family in ('iluminacion','envolventes_cajas','aparamenta') then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mIP\s*([0-6][0-9])\M','g') m  order by 1) else array[]::text[] end as ip,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*A\M','g') m where replace(m[1],',','.')::numeric<=2500 order by 1) else array[]::text[] end as current_a,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(1P\s*\+\s*N|3P\s*\+\s*N|[1-4]\s*P)(?!\s*\+)\M','g') m  order by 1) else array[]::text[] end as poles,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*MA\M','g') m  order by 1) else array[]::text[] end as sensitivity_ma,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*KA\M','g') m  order by 1) else array[]::text[] end as breaking_ka,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mCURVA\s*([BCD])\M','g') m  order by 1) else array[]::text[] end as curve,
case when family='aparamenta' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\mTIPO\s*(AC|A|F|B)\M','g') m  order by 1) else array[]::text[] end as rcd_type,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(H07Z1[- ]?K|H07V[- ]?K|RZ1[- ]?K|SZ1[- ]?K|RV[- ]?K|ES07Z1[- ]?K)(?=[^A-Z]|$)','g') m  order by 1) else array[]::text[] end as cable_type,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([1-9][0-9]?\s*[XG]\s*[0-9]+(?:[.,][0-9]+)?)(?![0-9.,])','g') m  order by 1) else array[]::text[] end as conductors_section,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*MM(?:2|²)\M','g') m  order by 1) else array[]::text[] end as section_mm2,
case when family='canalizaciones' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?:\m(?:DIAMETRO|DN|D[.]|M-)|[Ø⌀])\s*([0-9]+(?:[.,][0-9]+)?)(?![0-9.,])','g') m  order by 1) else array[]::text[] end as diameter_mm,
case when family='canalizaciones' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+)\s*N\M','g') m  order by 1) else array[]::text[] end as resistance_n,
case when family='iluminacion' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(EMPOTRADO|EMPOTRABLE|SUPERFICIE|SUSPENDIDO)\M','g') m  order by 1) else array[]::text[] end as mounting,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\((AS\+?)\)','g') m order by 1) else array[]::text[] end as cable_grade,
case when family='cables' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(AMARILLO[/ -]+VERDE|VERDE[/ -]+AMARILLO|AZUL|NEGRO|GRIS|MARRON|ROJO|BLANCO)\M','g') m order by 1) else array[]::text[] end as cable_color,
case when subcategory='emergencia' then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*H\M','g') m order by 1) else array[]::text[] end as autonomy_h,
case when subcategory in ('panel','bandeja') then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'(?<![0-9])([0-9]{2,4}\s*X\s*[0-9]{2,4})(?![0-9])','g') m order by 1) else array[]::text[] end as dimensions_token,
case when true then array(select distinct replace(regexp_replace(m[1],'[[:space:]]+','','g'),',','.') from regexp_matches(t,'\m(SCHNEIDER|LEGRAND|ABB|HAGER|SIEMENS|FOSNOVA|DISANO|AERLUX|ZEMPER|NORMALUX|ILUMINIA|LDVLIGHTING|LEDVANCE|PHILIPS|PRYSMIAN|MIGUELEZ|TOP CABLE|AISCAN|FAMATEL|SOLERA|JUNG|SIMON|NIESSEN|FERMAX|GOLMAR|TELEVES)\M','g') m  order by 1) else array[]::text[] end as brand_text from classified),
attributes as (
 select e.*,a.attrs,a.conflicts,
 case when t ~ '^\s*(MTS[.]|METROS?\M)' then 'm'
 when t ~ '^\s*(KGS[.]|KG\M)' then 'kg'
 when t ~ '\m(ROLLO|BOBINA|PACK|CAJA COMPLETA|PAQUETE)\M' then 'embalaje_mencionado'
 else 'desconocida' end as unit_hint,
 case when family='iluminacion' and t ~ '[0-9]+[.,]?[0-9]*\s*[-/]\s*[0-9]+[.,]?[0-9]*\s*W\M' then true
 when family='cables' and t ~ '[0-9]\s*\+\s*[0-9]' then true
 when family='aparamenta' and t ~ '\m(MAGNETOTERMICO|AUTOMATICO)\M' and t ~ '\mDIFERENCIAL\M' and subcategory<>'combinado' then true
 when family='aparamenta' and t ~ '(?<![0-9])[3-9][0-9]{3}\s*A\M' and t ~ '[0-9]\s*KA\M' then true
 when family='canalizaciones' and subcategory in ('tubo_corrugado','tubo_rigido','tubo') and t ~ '\+\s*(MANGUITO|ACCESORIO|CURVA|CODO)\M' then true
 else false end as ambiguity
 from extracted e cross join lateral (
 select coalesce(jsonb_object_agg(k,to_jsonb(v[1])) filter(where cardinality(v)=1),'{}'::jsonb) attrs,
 coalesce(array_agg(k order by k) filter(where cardinality(v)>1),array[]::text[]) conflicts
 from (values ('power_w',power_w),('lumens',lumens),('cct_k',cct_k),('ip',ip),('current_a',current_a),('poles',poles),('sensitivity_ma',sensitivity_ma),('breaking_ka',breaking_ka),('curve',curve),('rcd_type',rcd_type),('cable_type',cable_type),('conductors_section',conductors_section),('section_mm2',section_mm2),('diameter_mm',diameter_mm),('resistance_n',resistance_n),('mounting',mounting),('cable_grade',cable_grade),('cable_color',cable_color),('autonomy_h',autonomy_h),('dimensions_token',dimensions_token),('brand_text',brand_text)) z(k,v)
 ) a
),
result as (
 select *,case when family='sin_clasificar' then 'sin_clasificar'
 when family='servicios' then 'excluido'
 when cardinality(conflicts)>0 or ambiguity then 'conflicto'
 when subcategory in ('accesorio','otra','otro','tubo') then 'parcial'
 when subcategory='downlight' and not (attrs ? 'power_w') then 'parcial'
 when subcategory='emergencia' and not (attrs ? 'lumens') then 'parcial'
 when subcategory in ('magnetotermico','diferencial','combinado') and not (attrs ? 'poles' and attrs ? 'current_a') then 'parcial'
 when subcategory in ('diferencial','combinado') and not (attrs ? 'sensitivity_ma') then 'parcial'
 when subcategory='energia' and not (attrs ? 'conductors_section' or attrs ? 'section_mm2') then 'parcial'
 when subcategory in ('tubo_corrugado','tubo_rigido') and not (attrs ? 'diameter_mm') then 'parcial'
 else 'candidato' end as state
 from attributes
), per_item as (
select id,case when count(distinct family)=1 then min(family) else 'mixta' end family,
case when count(distinct family||'/'||subcategory)>1 or bool_or(state='conflicto') or count(distinct attrs)>1 then 'conflicto'
when bool_or(state='parcial') then 'parcial' else min(state) end state,
bool_or(attrs ? 'brand_text') brand_signal,
bool_or(unit_hint in ('m','kg')) explicit_unit_hint
from result group by id
) select family,state,count(*) articles,count(*) filter(where brand_signal) brand_signals,count(*) filter(where explicit_unit_hint) unit_signals from per_item group by family,state order by family,state;
