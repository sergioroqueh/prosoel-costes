-- R06B atomic release candidate. DO NOT apply without explicit authorization, verified private backup and review.
-- Generated from the already versioned candidate files. No writes to history or offer facts.
begin isolation level repeatable read;
set local lock_timeout='3s';
set local statement_timeout='120s';
select pg_advisory_xact_lock(hashtextextended('catalog-r06b-install',0));
do $$
begin
 if current_setting('server_version_num')::integer<150000 then raise exception 'STOP: PostgreSQL version';end if;
 if to_regclass('private.catalog_offer_pilot_users') is null or to_regprocedure('private.catalog_offer_pilot_v1()') is null then raise exception 'STOP: missing R03B';end if;
 if not has_schema_privilege('authenticated','private','usage') or not has_function_privilege('authenticated','private.catalog_offer_pilot_v1()','execute') or has_function_privilege('anon','private.catalog_offer_pilot_v1()','execute') then raise exception 'STOP: pilot guard grants';end if;
 if (select count(*) from private.catalog_offer_pilot_users p join auth.users u on u.id=p.user_id join public.app_users a on lower(a.email)=lower(u.email) where a.active and a.role='admin')<>1 then raise exception 'STOP: expected one valid pilot';end if;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('private','public') and p.proname in ('catalog_review_get_v1','catalog_review_append_v1','catalog_review_evidence_shape_v1','catalog_candidates_page_v1','catalog_candidate_observations_v1','catalog_navigation_options_v1')) or exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='private' and c.relname in ('catalog_review_events_v1','catalog_review_observations_v1','catalog_review_candidates_v1')) then raise exception 'STOP: conflicting R06B objects';end if;
 if not (select bool_and(relrowsecurity) from pg_class where oid in ('public.catalog_offer_batches'::regclass,'public.catalog_offer_facts'::regclass,'public.catalog_offer_sources'::regclass)) then raise exception 'STOP: source RLS';end if;
end $$;
create temporary table catalog_release_baseline on commit drop as
select (select count(*) from public.order_lines_effective) purchase_rows,
 (select count(*) from public.catalog_offer_batches) batches,
 (select count(*) from public.catalog_offer_facts) facts,
 (select count(*) from public.catalog_offer_sources) sources;

-- SOURCE scripts/catalog_offer_r03b_absolute_difference_patch.sql / blob 5ddf7fc4b3890c56c2d6bdb9b145a7e270219060
-- R03B.2 candidate incremental patch for an EXISTING R03B schema.
-- Not applied. Run only after isolated regression tests and explicit approval.
-- Preserves all existing rows and function ownership/grants. Do not rerun base DDL.

do $patch$
declare
 target regprocedure:=to_regprocedure('private.catalog_offer_import_v1(jsonb)');
 ddl text;
 old_rule constant text:='abs(diff-(printed-calculated))>0.011';
 new_rule constant text:='abs(diff-abs(printed-calculated))>0.011';
begin
 if target is null then raise exception 'STOP: existing importer not found'; end if;
 select pg_get_functiondef(target) into ddl;
 if strpos(ddl,old_rule)=0 and strpos(ddl,new_rule)>0 then
  raise notice 'Already corrected; no change';
  return;
 end if;
 if (length(ddl)-length(replace(ddl,old_rule,'')))/length(old_rule)<>1 or strpos(ddl,new_rule)>0 then
  raise exception 'STOP: unexpected importer definition';
 end if;
 if not exists(select 1 from pg_proc where oid=target and prosecdef) then
  raise exception 'STOP: unexpected importer security mode';
 end if;
 execute replace(ddl,old_rule,new_rule);
 if strpos(pg_get_functiondef(target),new_rule)=0 or strpos(pg_get_functiondef(target),old_rule)>0 then
  raise exception 'STOP: postcondition failed';
 end if;
end $patch$;


-- SOURCE scripts/catalog_review_r05b_schema.sql / blob f3933a91777ee6046245f5babc5a31463dbf5a92
-- R05B.1 candidate only. Do not execute in production without isolated validation.
-- Prerequisites: R03B existing pilot guard, order history and offer schema. No changes to either source.

create view private.catalog_review_observations_v1 with (security_invoker=true) as
-- R05B.1 candidate: source snapshot query, never export raw results outside the private workspace.
-- Includes blocked and undated observations, not just usable_for_prices.
with offer_conditions as (
 select provider,encode(sha256(convert_to(jsonb_agg(jsonb_build_array(id,fingerprint,fact) order by id)::text,'UTF8')),'hex') condition_revision
 from public.catalog_offer_facts where kind='condition' group by provider
), offer_provenance as (
 select s.fact_id,jsonb_agg(jsonb_build_object('batch_id',b.id,'file',b.filename,'workbook_sha256',b.workbook_sha256,'pdf_sha256',b.pdf_sha256,'sheet',s.sheet,'row',s.source_row,'raw',s.raw_row) order by b.id,s.sheet,s.source_row) provenance
 from public.catalog_offer_sources s join public.catalog_offer_batches b on b.id=s.batch_id
 group by s.fact_id
), raw as (
 select 'purchase'::text source,l.id::text observation_id,
 case when l.commercial_item_id is not null then 'commercial:'||l.commercial_item_id::text end commercial_identity,
 o.order_date observation_date,
 coalesce(l.usable_for_prices,false) and coalesce(l.net_unit_price,0)>0 and l.commercial_item_id is not null source_eligible,
 jsonb_build_object(
 'order_id',l.order_id,'commercial_item_id',l.commercial_item_id,'material_id',l.material_id,
 'supplier_id',o.supplier_id,'supplier',s.name,'supplier_reference',l.supplier_reference,
 'description_original',l.description_original,'corrected_reference',l.corrected_reference,
 'corrected_description',l.corrected_description,'quantity',l.quantity,'net',l.net_unit_price,
 'pvp',l.pvp,'discount_raw',l.discount_raw,'discount_components_raw',l.discount_components_raw,
 'total',l.total_price,'unit_header',o.unit_header,'line_kind',l.line_kind,
 'line_kind_review_status',l.line_kind_review_status,'price_validation_status',l.price_validation_status,
 'line_excluded',l.line_excluded,'order_excluded',l.order_excluded,
 'line_review_revision',l.line_review_revision,'order_review_revision',l.order_review_revision,
 'order_validation_status',o.validation_status,'order_reference',o.order_reference,
 'source_file',o.source_filename,'source_sha256',o.source_sha256,'source_row',l.source_row,
 'line_number',l.line_number,'manufacturer',c.manufacturer,'manufacturer_reference',c.manufacturer_reference,
 'match_status',c.match_status,'commercial_variant_key',c.commercial_variant_key,
 'material_review_status',m.review_status,'material_attributes',m.attributes,'base_unit',m.base_unit
 ) fact
 from public.order_lines_effective l
 left join public.orders o on o.id=l.order_id
 left join public.suppliers s on s.id=o.supplier_id
 left join public.commercial_items c on c.id=l.commercial_item_id
 left join public.materials m on m.id=l.material_id
 union all
 select 'offer',f.id::text,f.identity_key,f.offer_date,
 f.net>0 and f.raee>=0 and p.provenance is not null,
 jsonb_build_object('provider',f.provider,'brand',f.brand,'reference',f.reference,'unit',f.unit,
 'valid_until',f.valid_until,'net',f.net,'raee',f.raee,'offer_number',f.offer_number,
 'fingerprint',f.fingerprint,'fact',f.fact,'condition_revision',c.condition_revision,'provenance',p.provenance)
 from public.catalog_offer_facts f left join offer_conditions c on c.provider=f.provider
 left join offer_provenance p on p.fact_id=f.id where f.kind='price'
), revisions as (
 select raw.*,encode(sha256(convert_to(jsonb_build_array(source,observation_id,commercial_identity,observation_date,source_eligible,fact)::text,'UTF8')),'hex') fact_revision
 from raw
), identity_revisions as (
 select source,commercial_identity,
 encode(sha256(convert_to(jsonb_agg(jsonb_build_array(observation_id,fact_revision) order by observation_id)::text,'UTF8')),'hex') identity_revision
 from revisions where commercial_identity is not null group by source,commercial_identity
)
select r.*,i.identity_revision from revisions r left join identity_revisions i using(source,commercial_identity);

revoke all on private.catalog_review_observations_v1 from public,anon,authenticated;

create table private.catalog_review_events_v1 (
 id bigint generated always as identity primary key,
 source text not null check(source in ('purchase','offer')),
 observation_id text not null check(observation_id ~ '^[1-9][0-9]{0,18}$'),
 commercial_identity text not null,
 fact_revision text not null check(fact_revision ~ '^[0-9a-f]{64}$'),
 identity_revision text not null check(identity_revision ~ '^[0-9a-f]{64}$'),
 previous_event_id bigint references private.catalog_review_events_v1(id),
 decision text not null check(decision in ('draft','reviewed','rejected','conflict')),
 evidence jsonb not null check(jsonb_typeof(evidence)='object' and octet_length(evidence::text)<=65536),
 profile_version text not null default 'R05A-v1' check(profile_version='R05A-v1'),
 reviewer_id uuid not null,
 reviewed_at timestamptz not null default clock_timestamp()
);
create index catalog_review_events_lookup_v1 on private.catalog_review_events_v1(source,observation_id,id desc);
alter table private.catalog_review_events_v1 enable row level security;
revoke all on private.catalog_review_events_v1 from public,anon,authenticated;

-- Validate shape of a manual review, not authenticity of a document or technical approval.
-- No price, date of source, reviewer, approval or estimate_ready field supplied by the browser.
create function private.catalog_review_evidence_shape_v1(p_evidence jsonb,p_decision text) returns boolean
language plpgsql immutable set search_path='' as $$
declare k text; v jsonb; ev jsonb; term jsonb;
begin
 if p_decision is null or p_decision not in ('draft','reviewed','rejected','conflict')
 or p_evidence is null or jsonb_typeof(p_evidence) is distinct from 'object'
 or octet_length(p_evidence::text)>65536 then return false; end if;
 if exists(select 1 from jsonb_object_keys(p_evidence) x(k) where x.k not in
 ('manufacturer','manufacturerReference','subcategory','attributes','attributeEvidence','unit','quantityRule','scope','restriction','priceBasis','confirmations','notes','identityEvidence','commercialEvidence')) then return false; end if;
 if p_decision in ('rejected','conflict') and coalesce(length(btrim(p_evidence->>'notes')),0)=0 then return false; end if;
 if p_decision<>'reviewed' then return true; end if;
 if coalesce(jsonb_typeof(p_evidence->'manufacturer'),'')<>'string' or coalesce(length(btrim(p_evidence->>'manufacturer')),0) not between 1 and 200
 or coalesce(jsonb_typeof(p_evidence->'manufacturerReference'),'')<>'string' or coalesce(length(btrim(p_evidence->>'manufacturerReference')),0) not between 1 and 200
 or coalesce(p_evidence->>'subcategory','') not in ('downlight','panel','pantalla_estanca','campana','proyector','emergencia','magnetotermico','diferencial','combinado','energia','tubo_corrugado','tubo_rigido','fusible','contactor','bandeja','enchufe','conectividad','tierra')
 or coalesce(p_evidence->>'unit','') not in ('ud','m','kg','rollo 5 m','perfil 2 m')
 or p_evidence->>'scope' is distinct from 'supply_only'
 or p_evidence->>'restriction' is distinct from 'unrestricted'
 or p_evidence->>'priceBasis' is distinct from 'net_ex_vat_ex_raee'
 or jsonb_typeof(p_evidence->'attributes') is distinct from 'object'
 or jsonb_typeof(p_evidence->'attributeEvidence') is distinct from 'object'
 or p_evidence->'attributes'='{}'::jsonb
 or jsonb_typeof(p_evidence->'confirmations') is distinct from 'object'
 or not coalesce(p_evidence->'confirmations' @> '{"technical":true,"unit":true,"commercial":true,"comparability":true}'::jsonb,false)
 then return false; end if;
 for k,v in select key,value from jsonb_each(p_evidence->'attributes') loop
  ev:=p_evidence->'attributeEvidence'->k;
  if jsonb_typeof(v) not in ('number','string') or jsonb_typeof(ev) is distinct from 'object'
  or ev->'value' is distinct from v or coalesce(length(btrim(ev->>'document')),0)=0
  or coalesce(length(btrim(ev->>'locator')),0)=0 then return false; end if;
 end loop;
 for k in select unnest(array['identityEvidence','commercialEvidence']) loop
  ev:=p_evidence->k;
  if jsonb_typeof(ev) is distinct from 'object' or coalesce(length(btrim(ev->>'document')),0)=0 or coalesce(length(btrim(ev->>'locator')),0)=0 then return false; end if;
 end loop;
 term:=p_evidence->'quantityRule';
 if jsonb_typeof(term) is distinct from 'object' or coalesce(term->>'kind','') not in ('unrestricted','range','exact')
 or coalesce(length(btrim(term->>'evidence')),0)=0 then return false; end if;
 if term->>'kind'='exact' then
  if jsonb_typeof(term->'exact') is distinct from 'number' then return false; end if;
  if (term->>'exact')::numeric<=0 then return false; end if;
 elsif term->>'kind'='range' then
  if jsonb_typeof(term->'min') is distinct from 'number' or jsonb_typeof(term->'max') is distinct from 'number' then return false; end if;
  if (term->>'min')::numeric<=0 or (term->>'max')::numeric<(term->>'min')::numeric then return false; end if;
 end if;
 return true;
end $$;
revoke all on function private.catalog_review_evidence_shape_v1(jsonb,text) from public,anon,authenticated;

create function private.catalog_review_get_v1(p_source text,p_observation_id text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare obs record; latest record; event_history jsonb; result_state text;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_observation_id,'') !~ '^[1-9][0-9]{0,18}$' then raise exception 'Identidad inválida' using errcode='22023'; end if;
 select * into obs from private.catalog_review_observations_v1 where source=p_source and observation_id=p_observation_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002'; end if;
 select * into latest from private.catalog_review_events_v1 where source=p_source and observation_id=p_observation_id order by id desc limit 1;
 result_state:=case when not found then 'pending' when latest.fact_revision is distinct from obs.fact_revision or latest.identity_revision is distinct from obs.identity_revision then 'stale' else latest.decision end;
 select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('id',e.id::text,'previous_event_id',e.previous_event_id::text) order by e.id desc),'[]'::jsonb) into event_history
 from (select id,previous_event_id,decision,fact_revision,identity_revision,profile_version,reviewer_id,reviewed_at,evidence from private.catalog_review_events_v1 where source=p_source and observation_id=p_observation_id order by id desc limit 100) e;
 return jsonb_build_object('observation',to_jsonb(obs),'state',result_state,'latest_event_id',coalesce(latest.id,0)::text,'latestEvent',case when latest.id is null then null else to_jsonb(latest)||jsonb_build_object('id',latest.id::text,'previous_event_id',latest.previous_event_id::text) end,'history',event_history,'estimate_ready',false);
end $$;
revoke all on function private.catalog_review_get_v1(text,text) from public,anon,authenticated;
grant execute on function private.catalog_review_get_v1(text,text) to authenticated;

create function private.catalog_review_append_v1(p_source text,p_observation_id text,p_fact_revision text,p_identity_revision text,p_expected_event bigint,p_decision text,p_evidence jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare obs record; last_id bigint; new_id bigint;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_observation_id,'') !~ '^[1-9][0-9]{0,18}$'
 or coalesce(p_fact_revision,'') !~ '^[0-9a-f]{64}$' or coalesce(p_identity_revision,'') !~ '^[0-9a-f]{64}$'
 or p_expected_event is null or p_expected_event<0
 or not private.catalog_review_evidence_shape_v1(p_evidence,p_decision)
 then raise exception 'Revisión inválida' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('catalog-review-v1:'||p_source||':'||p_observation_id,0));
 select * into obs from private.catalog_review_observations_v1 where source=p_source and observation_id=p_observation_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002'; end if;
 if obs.fact_revision is distinct from p_fact_revision or obs.identity_revision is distinct from p_identity_revision then
 raise exception 'Evidencia modificada: recargar antes de revisar' using errcode='40001'; end if;
 select coalesce(max(id),0) into last_id from private.catalog_review_events_v1 where source=p_source and observation_id=p_observation_id;
 if last_id<>p_expected_event then raise exception 'Otra revisión ya guardada: recargar' using errcode='40001'; end if;
 if p_decision='reviewed' and (not coalesce(obs.source_eligible,false) or obs.observation_date is null or obs.commercial_identity is null or (p_source='offer' and p_evidence->>'unit' is distinct from obs.fact->>'unit')) then
 raise exception 'Fuente no elegible para revisión final' using errcode='22023'; end if;
 insert into private.catalog_review_events_v1(source,observation_id,commercial_identity,fact_revision,identity_revision,previous_event_id,decision,evidence,reviewer_id)
 values(p_source,p_observation_id,obs.commercial_identity,p_fact_revision,p_identity_revision,nullif(last_id,0),p_decision,p_evidence,auth.uid())
 returning id into new_id;
 return jsonb_build_object('event_id',new_id::text,'decision',p_decision,'estimate_ready',false);
end $$;
revoke all on function private.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb) from public,anon,authenticated;
grant execute on function private.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb) to authenticated;

create function public.catalog_review_get_v1(p_source text,p_observation_id text) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_review_get_v1(p_source,p_observation_id)$$;
create function public.catalog_review_append_v1(p_source text,p_observation_id text,p_fact_revision text,p_identity_revision text,p_expected_event bigint,p_decision text,p_evidence jsonb) returns jsonb
language sql security invoker set search_path='' as $$select private.catalog_review_append_v1(p_source,p_observation_id,p_fact_revision,p_identity_revision,p_expected_event,p_decision,p_evidence)$$;
revoke all on function public.catalog_review_get_v1(text,text),public.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb) from public,anon,authenticated;
grant execute on function public.catalog_review_get_v1(text,text),public.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb) to authenticated;


-- SOURCE scripts/catalog_review_navigation_r05b2.sql / blob fd14bfde1c773068bb6cb566b77117da342b03d9
-- R05B.2 candidate. Requires catalog_review_r05b_schema.sql already validated and installed.
-- Do not apply to production until isolated RLS/RPC tests. No price data in list endpoints.

create view private.catalog_review_candidates_v1 with (security_invoker=true) as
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
 case when count(distinct family||'/'||subcategory)=1 and not bool_or(state in ('conflicto','excluido','sin_clasificar') or cardinality(extra_conflicts)>0) and count(distinct all_attrs)=1 and count(distinct coalesce(unit_hint,''))=1 and count(distinct browse_value)=1 and not bool_or(browse_value is null) then min(browse_value::text)::jsonb end browse_value
 from profiled group by source,id
)
select source,id,family,subcategory,profile_state,browse_value from per_identity;
revoke all on private.catalog_review_candidates_v1 from public,anon,authenticated;

create function private.catalog_candidates_page_v1(p_source text default null,p_subcategory text default null,p_browse jsonb default null,p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare answer jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if (p_source is not null and p_source not in ('compra','oferta'))
 or (p_subcategory is not null and (length(p_subcategory)>60 or p_subcategory !~ '^[a-z_]+$'))
 or (p_browse is not null and (jsonb_typeof(p_browse) not in ('number','string') or octet_length(p_browse::text)>200))
 or (p_after_source is null)<>(p_after_id is null)
 or (p_after_source is not null and p_after_source not in ('compra','oferta'))
 or (p_after_id is not null and (length(p_after_id)<1 or length(p_after_id)>200))
 or p_limit is null or p_limit not between 1 and 100
 then raise exception 'Filtros inválidos' using errcode='22023'; end if;
 with page as (
 select c.source,c.id,c.family,c.subcategory,c.profile_state,c.browse_value
 from private.catalog_review_candidates_v1 c where c.browse_value is not null
 and (p_source is null or c.source=p_source)
 and (p_subcategory is null or c.subcategory=p_subcategory)
 and (p_browse is null or c.browse_value=p_browse)
 and (p_after_source is null or (c.source collate "C",c.id collate "C")>(p_after_source collate "C",p_after_id collate "C"))
 order by c.source collate "C",c.id collate "C" limit p_limit+1
 ), result as (select * from page order by source collate "C",id collate "C" limit p_limit)
 select jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('estimate_ready',false) order by r.source collate "C",r.id collate "C") from result r),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select jsonb_build_object('source',source,'id',id) from result order by source collate "C" desc,id collate "C" desc limit 1) else null end,
 'estimate_ready',false,'live_pagination',true) into answer;
 return answer;
end $$;
revoke all on function private.catalog_candidates_page_v1(text,text,jsonb,text,text,integer) from public,anon,authenticated;
grant execute on function private.catalog_candidates_page_v1(text,text,jsonb,text,text,integer) to authenticated;
create function public.catalog_candidates_page_v1(p_source text default null,p_subcategory text default null,p_browse jsonb default null,p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_candidates_page_v1(p_source,p_subcategory,p_browse,p_after_source,p_after_id,p_limit)$$;
revoke all on function public.catalog_candidates_page_v1(text,text,jsonb,text,text,integer) from public,anon,authenticated;
grant execute on function public.catalog_candidates_page_v1(text,text,jsonb,text,text,integer) to authenticated;

-- Identity lookup returns only observation locators/status, not a bulk price snapshot.
-- Each selected observation is fetched through the separate pilot-guarded review GET.
create function private.catalog_candidate_observations_v1(p_source text,p_id text,p_after text default null,p_limit integer default 30)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare src text; ident text; answer jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if p_source is null or p_source not in ('compra','oferta')
 or p_id is null or (p_source='compra' and p_id !~ '^[1-9][0-9]{0,18}$') or (p_source='oferta' and p_id !~ '^[0-9a-f]{64}$')
 or (p_after is not null and p_after !~ '^[1-9][0-9]{0,18}$')
 or p_limit is null or p_limit not between 1 and 100 then raise exception 'Identidad inválida' using errcode='22023'; end if;
 if not exists(select 1 from private.catalog_review_candidates_v1 c where c.source=p_source and c.id=p_id and c.browse_value is not null) then raise exception 'Candidato inexistente' using errcode='P0002'; end if;
 src:=case when p_source='compra' then 'purchase' else 'offer' end;
 ident:=case when p_source='compra' then 'commercial:'||p_id else p_id end;
 with page as (
 select o.source,o.observation_id,o.observation_date,o.source_eligible
 from private.catalog_review_observations_v1 o where o.source=src and o.commercial_identity=ident
 and (p_after is null or o.observation_id collate "C">p_after collate "C")
 order by o.observation_id collate "C" limit p_limit+1
 ), result as (select * from page order by observation_id collate "C" limit p_limit)
 select jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(r) order by r.observation_id collate "C") from result r),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select observation_id from result order by observation_id collate "C" desc limit 1) else null end,
 'estimate_ready',false) into answer;
 return answer;
end $$;
revoke all on function private.catalog_candidate_observations_v1(text,text,text,integer) from public,anon,authenticated;
grant execute on function private.catalog_candidate_observations_v1(text,text,text,integer) to authenticated;
create function public.catalog_candidate_observations_v1(p_source text,p_id text,p_after text default null,p_limit integer default 30)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_candidate_observations_v1(p_source,p_id,p_after,p_limit)$$;
revoke all on function public.catalog_candidate_observations_v1(text,text,text,integer) from public,anon,authenticated;
grant execute on function public.catalog_candidate_observations_v1(text,text,text,integer) to authenticated;


-- SOURCE scripts/catalog_navigation_options_r06b.sql / blob b372a94a2535fef4528d4ab0061aaa2775a76254
-- R06B candidate: pilot-only browse values with types preserved. No price data.

create function private.catalog_navigation_options_v1(p_subcategory text,p_source text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare answer jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if p_subcategory is null or p_subcategory not in ('downlight','panel','pantalla_estanca','campana','proyector','emergencia','magnetotermico','diferencial','combinado','energia','tubo_corrugado','tubo_rigido','fusible','contactor','bandeja','enchufe','conectividad','tierra')
 or (p_source is not null and p_source not in ('compra','oferta')) then raise exception 'Filtros inválidos' using errcode='22023'; end if;
 with options as (
 select browse_value,count(*)::integer candidate_count
 from private.catalog_review_candidates_v1
 where subcategory=p_subcategory and browse_value is not null and (p_source is null or source=p_source)
 group by browse_value order by browse_value limit 501
 )
 select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(o) order by browse_value),'[]'::jsonb),'truncated',count(*)>500,'estimate_ready',false)
 into answer from options o;
 if (answer->>'truncated')::boolean then
  answer:=jsonb_set(answer,'{items}',(select jsonb_agg(value order by ordinality) from jsonb_array_elements(answer->'items') with ordinality where ordinality<=500));
 end if;
 return answer;
end $$;
revoke all on function private.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
grant execute on function private.catalog_navigation_options_v1(text,text) to authenticated;
create function public.catalog_navigation_options_v1(p_subcategory text,p_source text default null)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_navigation_options_v1(p_subcategory,p_source)$$;
revoke all on function public.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
grant execute on function public.catalog_navigation_options_v1(text,text) to authenticated;


do $$
declare b record;f record;
begin
 select * into b from catalog_release_baseline;
 if b.purchase_rows<>(select count(*) from public.order_lines_effective) or b.batches<>(select count(*) from public.catalog_offer_batches) or b.facts<>(select count(*) from public.catalog_offer_facts) or b.sources<>(select count(*) from public.catalog_offer_sources) then raise exception 'STOP: source counts changed';end if;
 if (select count(*) from private.catalog_review_events_v1)<>0 then raise exception 'STOP: unexpected review rows';end if;
 if not (select relrowsecurity from pg_class where oid='private.catalog_review_events_v1'::regclass) then raise exception 'STOP: review RLS';end if;
 if has_table_privilege('authenticated','private.catalog_review_events_v1','select') or has_table_privilege('authenticated','private.catalog_review_events_v1','insert') or has_table_privilege('authenticated','private.catalog_review_candidates_v1','select') or has_table_privilege('authenticated','private.catalog_review_observations_v1','select') then raise exception 'STOP: direct private relation access';end if;
 for f in select p.oid,p.prosecdef,n.nspname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','private') and p.proname in ('catalog_review_get_v1','catalog_review_append_v1','catalog_candidates_page_v1','catalog_candidate_observations_v1','catalog_navigation_options_v1') loop
 if has_function_privilege('anon',f.oid,'execute') or not has_function_privilege('authenticated',f.oid,'execute') or (f.nspname='public' and f.prosecdef) or (f.nspname='private' and not f.prosecdef) then raise exception 'STOP: RPC privileges';end if;
 end loop;
 if exists(select 1 from public.catalog_offer_latest_v1 where estimate_ready) then raise exception 'STOP: estimates unlocked';end if;
end $$;
commit;
