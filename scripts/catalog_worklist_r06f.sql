-- R06F review assistance. No bulk approval, no evidence auto-confirmation.
begin;
create or replace view private.catalog_review_candidates_v1 with (security_invoker=true) as
-- R04B: extended candidate profiles; read-only, no equivalence or pricing approval.
-- R02 rules retained unchanged; prices and references never exported.
with input as (
 select distinct 'compra'::text source,commercial_item_id::text id,description_original description
 from public.order_lines_effective where usable_for_prices and net_unit_price>0 and commercial_item_id is not null
 union all
 select distinct 'oferta'::text source,identity_key::text id,fact->>'description' description
 from public.catalog_offer_latest_v1
),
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
),
typed as (
 select r.*,
 coalesce((select jsonb_object_agg(k,case when k=any(array['power_w','lumens','cct_k','current_a','sensitivity_ma','breaking_ka','section_mm2','diameter_mm','resistance_n','autonomy_h']) and v ~ '^[0-9]+(\.[0-9]+)?$' then to_jsonb(v::numeric)
 when k='mounting' and v in ('EMPOTRADO','EMPOTRABLE') then to_jsonb('EMPOTRADO'::text)
 else to_jsonb(v) end) from jsonb_each_text(attrs) x(k,v)),'{}'::jsonb) typed_attrs
 from result r
),
extended as (
 select t.*,typed_attrs || coalesce(e.extra,'{}'::jsonb) all_attrs,
 coalesce(e.extra_conflicts,array[]::text[]) extra_conflicts
 from typed t cross join lateral (
 select jsonb_object_agg(k,case when k in ('coil_v','socket_a','earth_section_mm2') then to_jsonb(replace(vals[1],',','.')::numeric) else to_jsonb(vals[1]) end) filter(where cardinality(vals)=1) extra,
 array_agg(k order by k) filter(where cardinality(vals)>1) extra_conflicts
 from (values ('fuse_class',case when subcategory='fusible' then array(select distinct m[1] from regexp_matches(t.t,'\m(GG|GL|AM|GPV)\M','g') m) else array[]::text[] end),
('fuse_size',case when subcategory='fusible' then array(select distinct m[1] from regexp_matches(t.t,'\m(NH\s*00|NH\s*[0-4]|10\s*X\s*38|14\s*X\s*51|22\s*X\s*58)\M','g') m) else array[]::text[] end),
('coil_v',case when subcategory='contactor' then array(select distinct m[1] from regexp_matches(t.t,'\mBOBINA\s*([0-9]+)\s*V\M','g') m) else array[]::text[] end),
('coil_type',case when subcategory='contactor' then array(select distinct m[1] from regexp_matches(t.t,'\mBOBINA\s*[0-9]+\s*V\s*(AC|DC)\M','g') m) else array[]::text[] end),
('tray_material',case when subcategory='bandeja' then array(select distinct m[1] from regexp_matches(t.t,'\m(PVC|ACERO INOXIDABLE|GALVANIZADA|GALVANIZADO|ALUMINIO)\M','g') m) else array[]::text[] end),
('tray_type',case when subcategory='bandeja' then array(select distinct m[1] from regexp_matches(t.t,'\m(PERFORADA|CIEGA|REJILLA|ESCALERA)\M','g') m) else array[]::text[] end),
('socket_type',case when subcategory='enchufe' then array(select distinct m[1] from regexp_matches(t.t,'\m(SCHUKO|CEE)\M','g') m) else array[]::text[] end),
('socket_a',case when subcategory='enchufe' then array(select distinct m[1] from regexp_matches(t.t,'(?<![0-9.,])([0-9]+)\s*A\M','g') m) else array[]::text[] end),
('data_category',case when subcategory='conectividad' then array(select distinct m[1] from regexp_matches(t.t,'\mCAT[ -]?([567][AE]?)\M','g') m) else array[]::text[] end),
('data_kind',case when subcategory='conectividad' then array(select distinct m[1] from regexp_matches(t.t,'\m(CONECTOR|LATIGUILLO|CABLE|TOMA|PATCH PANEL)\M','g') m) else array[]::text[] end),
('data_shield',case when subcategory='conectividad' then array(select distinct m[1] from regexp_matches(t.t,'\m(U/UTP|F/UTP|S/FTP|UTP|FTP|STP)\M','g') m) else array[]::text[] end),
('earth_section_mm2',case when subcategory='tierra' and t.t ~ '\mCOBRE DESNUDO\M' then array(select distinct m[1] from regexp_matches(t.t,'(?<![0-9.,])([0-9]+(?:[.,][0-9]+)?)\s*MM2\M','g') m) else array[]::text[] end),
('earth_kind',case when subcategory='tierra' then array(select distinct m[1] from regexp_matches(t.t,'\m(COBRE DESNUDO|PICA DE TIERRA|SECCIONAMIENTO TIERRA)\M','g') m) else array[]::text[] end)) a(k,vals)
 ) e
),
profiles as (
 select t.*,
 case subcategory
 when 'downlight' then array['power_w','lumens','cct_k','ip','mounting']
 when 'panel' then array['power_w','lumens','cct_k','ip','mounting','dimensions_token']
 when 'pantalla_estanca' then array['power_w','lumens','cct_k','ip','mounting']
 when 'campana' then array['power_w','lumens','cct_k','ip']
 when 'proyector' then array['power_w','lumens','cct_k','ip']
 when 'emergencia' then array['lumens','autonomy_h','ip','mounting']
 when 'magnetotermico' then array['poles','current_a','curve','breaking_ka']
 when 'diferencial' then array['poles','current_a','sensitivity_ma','rcd_type']
 when 'combinado' then array['poles','current_a','curve','breaking_ka','sensitivity_ma','rcd_type']
 when 'energia' then array['cable_type','conductors_section','cable_grade']
 when 'tubo_corrugado' then array['diameter_mm','resistance_n']
 when 'tubo_rigido' then array['diameter_mm','resistance_n']
 when 'fusible' then array['current_a','fuse_class','fuse_size']
 when 'contactor' then array['poles','current_a','coil_v','coil_type']
 when 'bandeja' then array['dimensions_token','tray_material','tray_type']
 when 'enchufe' then array['socket_type','socket_a']
 when 'conectividad' then array['data_kind','data_category','data_shield']
 when 'tierra' then array['earth_kind','earth_section_mm2']
 else null::text[] end required
 from extended t
),
profiled as (
 select p.*,
 case when required is null then null else array(select k from unnest(required) k where not (all_attrs ? k) order by k) end missing,
 case when state not in ('candidato','parcial') or cardinality(extra_conflicts)>0 then null
 when subcategory in ('downlight','panel','pantalla_estanca','campana','proyector') then typed_attrs->'power_w'
 when subcategory='emergencia' then typed_attrs->'lumens'
 when subcategory in ('magnetotermico','diferencial','combinado') then typed_attrs->'current_a'
 when subcategory='energia' then typed_attrs->'conductors_section'
 when subcategory in ('tubo_corrugado','tubo_rigido') then typed_attrs->'diameter_mm'
 when subcategory in ('fusible','contactor') then all_attrs->'current_a'
 when subcategory='bandeja' then all_attrs->'dimensions_token'
 when subcategory='enchufe' then all_attrs->'socket_type'
 when subcategory='conectividad' then all_attrs->'data_category'
 when subcategory='tierra' then all_attrs->'earth_section_mm2'
 else null end browse_value
 from profiles p
),
per_identity as (
 select source,id,
 case when count(distinct family)=1 then min(family) else 'mixta' end family,
 case when count(distinct subcategory)=1 then min(subcategory) else 'mixta' end subcategory,
 case when count(distinct family||'/'||subcategory)>1 or bool_or(state='conflicto' or cardinality(extra_conflicts)>0) or count(distinct all_attrs)>1 or count(distinct coalesce(unit_hint,''))>1 then 'conflicto'
 when bool_or(state='excluido') then 'excluido'
 when bool_or(state='sin_clasificar') then 'sin_clasificar'
 when bool_or(required is null) then 'perfil_no_definido'
 when bool_or(state='parcial') or bool_or(cardinality(missing)>0) then 'incompleto'
 else 'perfil_minimo_completo' end profile_state,
 case when count(distinct family||'/'||subcategory)=1 and not bool_or(state in ('conflicto','excluido','sin_clasificar') or cardinality(extra_conflicts)>0) and count(distinct all_attrs)=1 and count(distinct coalesce(unit_hint,''))=1 and count(distinct browse_value)=1 and not bool_or(browse_value is null) then min(browse_value::text)::jsonb end browse_value,
 case when count(distinct all_attrs)=1 then min(all_attrs::text)::jsonb else '{}'::jsonb end suggested_attributes
 from profiled group by source,id
)
select source,id,family,subcategory,profile_state,browse_value,case when browse_value is not null then suggested_attributes else '{}'::jsonb end suggested_attributes from per_identity;
revoke all on private.catalog_review_candidates_v1 from public,anon,authenticated;

create function private.catalog_worklist_v1(p_subcategory text,p_source text default null,p_priority text default 'pending',p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare answer jsonb; today date:=(statement_timestamp() at time zone 'Europe/Madrid')::date;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if private.catalog_profile_fields_v1(p_subcategory) is null
 or (p_source is not null and p_source not in ('compra','oferta'))
 or coalesce(p_priority,'') not in ('pending','first','complete','stale','reviewed','blocked','closed','all')
 or (p_after_source is null)<>(p_after_id is null)
 or (p_after_source is not null and p_after_source not in ('compra','oferta'))
 or (p_after_id is not null and length(p_after_id) not between 1 and 200)
 or p_limit is null or p_limit not between 1 and 100 then raise exception 'Filtros inválidos' using errcode='22023';end if;
 with scope as materialized (
  select c.*,case when c.source='compra' then 'purchase' else 'offer' end obs_source,
  case when c.source='compra' then 'commercial:'||c.id else c.id end ident
  from private.catalog_review_candidates_v1 c where c.subcategory=p_subcategory and (p_source is null or c.source=p_source)
 ), obs as materialized (select * from private.catalog_review_observations_v1),
 dates as (
  select c.source,c.id,max(o.observation_date) filter(where o.observation_date<=today) latest,bool_or(o.observation_date is null) undated
  from scope c left join obs o on o.source=c.obs_source and o.commercial_identity=c.ident group by c.source,c.id
 ), ranked as (
  select c.*,d.latest,d.undated,o.observation_id,o.source_eligible,o.fact_revision,o.identity_revision,o.fact->>'valid_until' valid_until,
  count(o.observation_id) over(partition by c.source,c.id) same_day,
  row_number() over(partition by c.source,c.id order by o.observation_id collate "C") rn
  from scope c join dates d using(source,id) left join obs o on o.source=c.obs_source and o.commercial_identity=c.ident and o.observation_date=d.latest
 ), states as (
  select x.*,r.id review_id,
  case when x.browse_value is null or x.undated or x.same_day<>1 or x.source_eligible is distinct from true or (x.obs_source='offer' and (x.valid_until is null or x.valid_until::date<today)) then 'blocked'
   when r.id is not null and (r.fact_revision is distinct from x.fact_revision or r.identity_revision is distinct from x.identity_revision) then 'stale'
   when r.decision='reviewed' and private.catalog_review_evidence_shape_v1(r.evidence,'reviewed') then 'reviewed'
   when r.decision in ('rejected','conflict') then 'closed'
   when x.profile_state='perfil_minimo_completo' then 'first'
   else 'complete' end priority
  from ranked x left join lateral(select e.* from private.catalog_review_events_v1 e where e.source=x.obs_source and e.observation_id=x.observation_id order by e.id desc limit 1) r on true
  where x.rn=1
 ), group_counts as (
  select source,browse_value,priority,count(*)::integer candidate_count from states group by source,browse_value,priority
 ), page as (
  select source,id,subcategory,profile_state,browse_value,priority,
    case when priority<>'blocked' then observation_id end observation_id,
    case when priority<>'blocked' then latest end observation_date,
    case when priority in ('first','complete','stale') then suggested_attributes else '{}'::jsonb end suggested_attributes
  from states where (p_priority='all' or priority=p_priority or p_priority='pending' and priority in ('first','complete','stale'))
   and (p_after_source is null or (source collate "C",id collate "C")>(p_after_source collate "C",p_after_id collate "C"))
  order by source collate "C",id collate "C" limit p_limit+1
 ), result as (select * from page order by source collate "C",id collate "C" limit p_limit)
 select jsonb_build_object(
  'counts',jsonb_build_object('first',(select count(*) from states where priority='first'),'complete',(select count(*) from states where priority='complete'),'stale',(select count(*) from states where priority='stale'),'reviewed',(select count(*) from states where priority='reviewed'),'blocked',(select count(*) from states where priority='blocked'),'closed',(select count(*) from states where priority='closed')),
  'groups',coalesce((select jsonb_agg(to_jsonb(g) order by g.source,g.browse_value,g.priority) from (select * from group_counts order by source,browse_value,priority limit 500) g),'[]'::jsonb),
  'groups_truncated',(select count(*)>500 from group_counts),
  'items',coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('estimate_ready',false) order by r.source collate "C",r.id collate "C") from result r),'[]'::jsonb),
  'next_cursor',case when (select count(*) from page)>p_limit then (select jsonb_build_object('source',source,'id',id) from result order by source collate "C" desc,id collate "C" desc limit 1) else null end,
  'estimate_ready',false) into answer;
 return answer;
end $$;
revoke all on function private.catalog_worklist_v1(text,text,text,text,text,integer) from public,anon,authenticated;
grant execute on function private.catalog_worklist_v1(text,text,text,text,text,integer) to authenticated;
create function public.catalog_worklist_v1(p_subcategory text,p_source text default null,p_priority text default 'pending',p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_worklist_v1(p_subcategory,p_source,p_priority,p_after_source,p_after_id,p_limit)$$;
revoke all on function public.catalog_worklist_v1(text,text,text,text,text,integer) from public,anon,authenticated;
grant execute on function public.catalog_worklist_v1(text,text,text,text,text,integer) to authenticated;
commit;
