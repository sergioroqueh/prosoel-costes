-- R06F consolidated release; DO NOT apply without verified backup and scope authorization.
-- One transaction, no data ingestion, all approval/range gates OFF.
begin isolation level repeatable read;
set local lock_timeout='3s';
set local statement_timeout='120s';
select pg_advisory_xact_lock(hashtextextended('catalog-r06f-install',0));
do $$ begin
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('private','public') and p.proname in ('catalog_review_get_v1','catalog_review_append_v1','catalog_candidates_page_v1','catalog_candidate_observations_v1','catalog_navigation_options_v1','catalog_review_search_v1','catalog_approval_get_v1','catalog_approval_append_v1','catalog_range_preview_v1','catalog_worklist_v1','catalog_onelec_preflight_v1','catalog_onelec_import_v1','catalog_profile_fields_v1','catalog_attribute_valid_v1','catalog_review_complete_v1','catalog_numeric_stats_v1'))
 or exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='private' and c.relname in ('catalog_release_gate_v1','catalog_approval_events_v1','catalog_review_events_v1','catalog_review_observations_v1','catalog_review_candidates_v1'))
 then raise exception 'STOP: partial installation or object collision';end if;
end $$;
create temporary table catalog_r06f_source_baseline on commit drop as
select
 (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.order_lines_effective x) purchases,
 (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_batches x) batches,
 (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_facts x) facts,
 (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.batch_id,x.sheet,x.source_row),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_sources x) sources;

-- SOURCE scripts/catalog_release_r06b.sql / blob a3d62e34bbfa563cbf7e4f9c3413d819861d8bc7
-- R06B atomic release candidate. DO NOT apply without explicit authorization, verified private backup and review.
-- Generated from the already versioned candidate files. No writes to history or offer facts.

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



-- SOURCE scripts/catalog_documentary_r06d.sql / blob c62e5acf743c882125a8b12555c45b4a46c07e31
-- R06D candidate, install only after R06B and verified backup. No source changes and no approval.

create function private.catalog_profile_fields_v1(p_subcategory text) returns text[]
language sql immutable set search_path='' as $$
 select case p_subcategory
 when 'downlight' then array['power_w','lumens','cct_k','ip','mounting']
 when 'panel' then array['power_w','lumens','cct_k','ip','mounting','dimensions_token']
 when 'pantalla_estanca' then array['power_w','lumens','cct_k','ip','mounting']
 when 'campana' then array['power_w','lumens','cct_k','ip']
 when 'proyector' then array['power_w','lumens','cct_k','ip']
 when 'emergencia' then array['lumens','autonomy_h','ip','mounting']
 when 'magnetotermico' then array['poles','current_a','curve','breaking_ka','breaking_standard']
 when 'diferencial' then array['poles','current_a','sensitivity_ma','rcd_type']
 when 'combinado' then array['poles','current_a','curve','breaking_ka','breaking_standard','sensitivity_ma','rcd_type']
 when 'energia' then array['cable_type','conductors_section','cable_grade','conductor_material','cpr_class']
 when 'tubo_corrugado' then array['diameter_mm','resistance_n','material']
 when 'tubo_rigido' then array['diameter_mm','resistance_n','material']
 when 'fusible' then array['current_a','fuse_class','fuse_size','voltage_v']
 when 'contactor' then array['poles','current_a','coil_v','coil_type','utilization_category']
 when 'bandeja' then array['dimensions_token','tray_material','tray_type']
 when 'enchufe' then array['socket_type','socket_a','voltage_v','mounting']
 when 'conectividad' then array['data_kind','data_category','data_shield']
 when 'tierra' then array['earth_kind','earth_section_mm2']
 else null::text[] end
$$;
revoke all on function private.catalog_profile_fields_v1(text) from public,anon,authenticated;

create function private.catalog_attribute_valid_v1(p_key text,p_value jsonb) returns boolean
language plpgsql immutable set search_path='' as $$
begin
 if p_key=any(array['power_w','lumens','cct_k','autonomy_h','current_a','breaking_ka','sensitivity_ma','diameter_mm','resistance_n','voltage_v','coil_v','socket_a','earth_section_mm2']) then
  return case when jsonb_typeof(p_value)='number' then (p_value #>> '{}')::numeric>0 else false end;
 end if;
 return coalesce(jsonb_typeof(p_value)='string' and length(btrim(p_value #>> '{}')) between 1 and 200,false);
end $$;
revoke all on function private.catalog_attribute_valid_v1(text,jsonb) from public,anon,authenticated;

create function private.catalog_review_complete_v1(p_evidence jsonb) returns boolean
language plpgsql immutable set search_path='' as $$
declare keys text[]; k text; v jsonb; ev jsonb;
begin
 keys:=private.catalog_profile_fields_v1(p_evidence->>'subcategory');
 if keys is null or jsonb_typeof(p_evidence->'attributes') is distinct from 'object' or jsonb_typeof(p_evidence->'attributeEvidence') is distinct from 'object' then return false;end if;
 foreach k in array keys loop
  v:=p_evidence->'attributes'->k;ev:=p_evidence->'attributeEvidence'->k;
  if not coalesce(private.catalog_attribute_valid_v1(k,v),false) or jsonb_typeof(ev) is distinct from 'object' or ev->'value' is distinct from v
   or jsonb_typeof(ev->'document') is distinct from 'string' or coalesce(length(btrim(ev->>'document')),0) not between 1 and 500
   or jsonb_typeof(ev->'locator') is distinct from 'string' or coalesce(length(btrim(ev->>'locator')),0) not between 1 and 500 then return false;end if;
 end loop;
 -- Additional unknown fields are held rather than silently treated as comparable.
 if exists(select 1 from jsonb_object_keys(p_evidence->'attributes') x(k) where not(x.k=any(keys)))
 or exists(select 1 from jsonb_object_keys(p_evidence->'attributeEvidence') x(k) where not(x.k=any(keys))) then return false;end if;
 foreach k in array array['identityEvidence','commercialEvidence'] loop
  ev:=p_evidence->k;
  if jsonb_typeof(ev->'document') is distinct from 'string' or coalesce(length(btrim(ev->>'document')),0) not between 1 and 500
   or jsonb_typeof(ev->'locator') is distinct from 'string' or coalesce(length(btrim(ev->>'locator')),0) not between 1 and 500 then return false;end if;
 end loop;
 return true;
end $$;
revoke all on function private.catalog_review_complete_v1(jsonb) from public,anon,authenticated;

create or replace function private.catalog_review_evidence_shape_v1(p_evidence jsonb,p_decision text) returns boolean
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
 return private.catalog_review_complete_v1(p_evidence);
end $$;

-- Filtered discovery of current reviewed evidence, not an estimation snapshot.
-- No price, brand or other commercial facts returned in list rows.
create function private.catalog_review_search_v1(p_subcategory text,p_source text,p_browse jsonb,p_query jsonb,p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cutoff date; age_days integer; qty numeric; brand text; unit text; attrs jsonb; k text; v jsonb; answer jsonb; keys text[];
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 keys:=private.catalog_profile_fields_v1(p_subcategory);
 if keys is null or (p_source is not null and p_source not in ('compra','oferta'))
 or (p_browse is not null and (jsonb_typeof(p_browse) not in ('number','string') or octet_length(p_browse::text)>200))
 or jsonb_typeof(p_query) is distinct from 'object' or octet_length(p_query::text)>10000
 or (p_after_source is null)<>(p_after_id is null) or (p_after_source is not null and p_after_source not in ('compra','oferta'))
 or (p_after_id is not null and (length(p_after_id)<1 or length(p_after_id)>200))
 or p_limit is null or p_limit not between 1 and 100 then raise exception 'Filtros inválidos' using errcode='22023';end if;
 if exists(select 1 from jsonb_object_keys(p_query) x(k) where x.k not in ('brand','unit','quantity','asOf','ageDays','attributes')) then raise exception 'Filtro desconocido' using errcode='22023';end if;
 if jsonb_typeof(p_query->'asOf') is distinct from 'string' or p_query->>'asOf' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Fecha requerida' using errcode='22023';end if;
 begin cutoff:=(p_query->>'asOf')::date;exception when datetime_field_overflow or invalid_datetime_format then raise exception 'Fecha inválida' using errcode='22023';end;
 if to_char(cutoff,'YYYY-MM-DD')<>p_query->>'asOf' or cutoff>current_date then raise exception 'Fecha inválida' using errcode='22023';end if;
 brand:=p_query->>'brand';unit:=p_query->>'unit';
 if brand is not null and (jsonb_typeof(p_query->'brand')<>'string' or length(btrim(brand)) not between 1 and 200)
 or unit is not null and unit not in ('ud','m','kg','rollo 5 m','perfil 2 m') then raise exception 'Marca o unidad inválida' using errcode='22023';end if;
 if p_query->>'quantity' is not null then
  if jsonb_typeof(p_query->'quantity')<>'number' then raise exception 'Cantidad inválida' using errcode='22023';end if;
  qty:=(p_query->>'quantity')::numeric;if qty<=0 then raise exception 'Cantidad inválida' using errcode='22023';end if;
 end if;
 if p_query->>'ageDays' is not null then
  if jsonb_typeof(p_query->'ageDays')<>'number' or (p_query->>'ageDays') !~ '^[0-9]{1,4}$' then raise exception 'Antigüedad inválida' using errcode='22023';end if;
  age_days:=(p_query->>'ageDays')::integer;if age_days not between 1 and 3650 then raise exception 'Antigüedad inválida' using errcode='22023';end if;
 end if;
 attrs:=p_query->'attributes';if jsonb_typeof(attrs) is distinct from 'object' then raise exception 'Atributos inválidos' using errcode='22023';end if;
 for k,v in select key,value from jsonb_each(attrs) loop
  if not(k=any(keys)) or not private.catalog_attribute_valid_v1(k,v) then raise exception 'Atributo inválido' using errcode='22023';end if;
 end loop;
 with candidate as materialized (
  select c.*,case when c.source='compra' then 'purchase' else 'offer' end obs_source,
   case when c.source='compra' then 'commercial:'||c.id else c.id end obs_identity
  from private.catalog_review_candidates_v1 c where c.subcategory=p_subcategory and c.browse_value is not null
   and (p_source is null or c.source=p_source) and (p_browse is null or c.browse_value=p_browse)
 ), dates as (
  select c.source,c.id,max(o.observation_date) filter(where o.observation_date<=cutoff) latest,
   bool_or(o.observation_date is null) undated
  from candidate c join private.catalog_review_observations_v1 o on o.source=c.obs_source and o.commercial_identity=c.obs_identity group by c.source,c.id
 ), latest as (
  select c.source,c.id,o.source obs_source,o.observation_id,o.observation_date,o.source_eligible,o.fact,o.fact_revision,o.identity_revision,count(*) over(partition by c.source,c.id) same_day
  from candidate c join dates d using(source,id)
  join private.catalog_review_observations_v1 o on o.source=c.obs_source and o.commercial_identity=c.obs_identity and o.observation_date=d.latest
  where not d.undated
 ), matches as (
  select l.id,l.source as csource
  from latest l
  join lateral(select e.* from private.catalog_review_events_v1 e where e.source=l.obs_source and e.observation_id=l.observation_id order by e.id desc limit 1) e on true
  where l.same_day=1 and l.source_eligible and e.decision='reviewed'
  and e.fact_revision=l.fact_revision and e.identity_revision=l.identity_revision
  and (e.reviewed_at at time zone 'Europe/Madrid')::date<=cutoff
  and private.catalog_review_evidence_shape_v1(e.evidence,'reviewed')
  and e.evidence->>'subcategory'=p_subcategory
  and (l.obs_source<>'offer' or (e.evidence->>'unit'=l.fact->>'unit' and (l.fact->>'valid_until')::date>=cutoff))
  and (brand is null or upper(btrim(e.evidence->>'manufacturer'))=upper(btrim(brand)))
  and (unit is null or e.evidence->>'unit'=unit)
  and (age_days is null or l.obs_source<>'purchase' or cutoff-l.observation_date<=age_days)
  and (qty is null or case e.evidence->'quantityRule'->>'kind' when 'unrestricted' then true when 'exact' then qty=(e.evidence->'quantityRule'->>'exact')::numeric when 'range' then qty between (e.evidence->'quantityRule'->>'min')::numeric and (e.evidence->'quantityRule'->>'max')::numeric else false end)
  and not exists(select 1 from jsonb_each(attrs) a where case when jsonb_typeof(a.value)='number' then (e.evidence->'attributes'->a.key) is distinct from a.value else upper(btrim(e.evidence->'attributes'->>a.key)) is distinct from upper(btrim(a.value #>> '{}')) end)
 ), page as (
  select c.source,c.id,c.family,c.subcategory,c.profile_state,c.browse_value
  from candidate c join matches m on m.csource=c.source and m.id=c.id
  where p_after_source is null or (c.source collate "C",c.id collate "C")>(p_after_source collate "C",p_after_id collate "C")
  order by c.source collate "C",c.id collate "C" limit p_limit+1
 ), result as (select * from page order by source collate "C",id collate "C" limit p_limit)
 select jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('estimate_ready',false) order by r.source collate "C",r.id collate "C") from result r),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select jsonb_build_object('source',source,'id',id) from result order by source collate "C" desc,id collate "C" desc limit 1) else null end,
 'estimate_ready',false,'reviewed_only',true) into answer;
 return answer;
end $$;
revoke all on function private.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) from public,anon,authenticated;
grant execute on function private.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) to authenticated;
create function public.catalog_review_search_v1(p_subcategory text,p_source text,p_browse jsonb,p_query jsonb,p_after_source text default null,p_after_id text default null,p_limit integer default 30)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_review_search_v1(p_subcategory,p_source,p_browse,p_query,p_after_source,p_after_id,p_limit)$$;
revoke all on function public.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) from public,anon,authenticated;
grant execute on function public.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) to authenticated;



-- SOURCE scripts/catalog_approval_r06e.sql / blob a4689e73142ed554f344e1e78859dea9cbdf8d34
-- R06E candidate. Install only after R06B/R06D, verified backup and explicit release approval.
-- Both gates initially OFF. No client RPC may change them. No source modifications.

create table private.catalog_release_gate_v1 (
 singleton boolean primary key default true check(singleton),
 approvals_enabled boolean not null default false,
 ranges_enabled boolean not null default false,
 check(not ranges_enabled or approvals_enabled)
);
insert into private.catalog_release_gate_v1 default values;
alter table private.catalog_release_gate_v1 enable row level security;
revoke all on private.catalog_release_gate_v1 from public,anon,authenticated;

create table private.catalog_approval_events_v1 (
 id bigint generated always as identity primary key,
 source text not null check(source in ('purchase','offer')),
 observation_id text not null check(observation_id ~ '^[1-9][0-9]{0,18}$'),
 commercial_identity text not null,
 fact_revision text not null check(fact_revision ~ '^[0-9a-f]{64}$'),
 identity_revision text not null check(identity_revision ~ '^[0-9a-f]{64}$'),
 review_event_id bigint not null references private.catalog_review_events_v1(id),
 previous_event_id bigint references private.catalog_approval_events_v1(id),
 decision text not null check(decision in ('approved','revoked')),
 policy_version text not null default 'R06E-v1' check(policy_version='R06E-v1'),
 document text not null check(length(btrim(document)) between 1 and 500),
 locator text not null check(length(btrim(locator)) between 1 and 500),
 reason text not null check(length(btrim(reason)) between 1 and 2000),
 approver uuid not null,
 decided_at timestamptz not null default clock_timestamp()
);
create index catalog_approval_lookup_v1 on private.catalog_approval_events_v1(source,observation_id,id desc);
alter table private.catalog_approval_events_v1 enable row level security;
revoke all on private.catalog_approval_events_v1 from public,anon,authenticated;

-- Latest source version must be uniquely dated and current at time of approval.
-- Casefolded manufacturer/reference are only collision keys, never silently merge variants.
create function private.catalog_approval_get_v1(p_source text,p_id text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare o record;r record;a record;state text;g record;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_id,'') !~ '^[1-9][0-9]{0,18}$' then raise exception 'Identidad inválida' using errcode='22023';end if;
 select * into o from private.catalog_review_observations_v1 where source=p_source and observation_id=p_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002';end if;
 select * into r from private.catalog_review_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into a from private.catalog_approval_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into g from private.catalog_release_gate_v1 where singleton;
 state:=case when a.id is null then 'pending' when a.decision='revoked' then 'revoked'
 when a.review_event_id is distinct from r.id or a.fact_revision is distinct from o.fact_revision or a.identity_revision is distinct from o.identity_revision
 or r.decision is distinct from 'reviewed' or o.source_eligible is distinct from true
 or not coalesce(private.catalog_review_evidence_shape_v1(r.evidence,'reviewed'),false)
 or o.observation_date is null or o.observation_date>(clock_timestamp() at time zone 'Europe/Madrid')::date
 or (o.source='offer' and (o.fact->>'valid_until' is null or (o.fact->>'valid_until')::date<(clock_timestamp() at time zone 'Europe/Madrid')::date))
 then 'stale' else 'approved' end;
 return jsonb_build_object('state',state,'latest_approval_id',coalesce(a.id,0)::text,'review_event_id',coalesce(r.id,0)::text,
 'fact_revision',o.fact_revision,'identity_revision',o.identity_revision,
 'approval_writes_enabled',coalesce(g.approvals_enabled,false),'ranges_enabled',coalesce(g.ranges_enabled,false),
 'last_decision',case when a.id is null then null else jsonb_build_object('decision',a.decision,'document',a.document,'locator',a.locator,'reason',a.reason,'decided_at',a.decided_at) end,
 'estimate_ready',false);
end $$;
revoke all on function private.catalog_approval_get_v1(text,text) from public,anon,authenticated;
grant execute on function private.catalog_approval_get_v1(text,text) to authenticated;
create function public.catalog_approval_get_v1(p_source text,p_id text) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_approval_get_v1(p_source,p_id)$$;
revoke all on function public.catalog_approval_get_v1(text,text) from public,anon,authenticated;
grant execute on function public.catalog_approval_get_v1(text,text) to authenticated;

create function private.catalog_approval_append_v1(p_source text,p_id text,p_fact_revision text,p_identity_revision text,p_review_event bigint,p_expected_approval bigint,p_decision text,p_document text,p_locator text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o record;r record;a record;g record;new_id bigint;today date:=(clock_timestamp() at time zone 'Europe/Madrid')::date;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 select * into g from private.catalog_release_gate_v1 where singleton for share;
 -- Revocation remains possible for an existing approval even if new approvals are disabled.
 if p_decision='approved' and not coalesce(g.approvals_enabled,false) then raise exception 'Aprobación desactivada' using errcode='55000';end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_id,'') !~ '^[1-9][0-9]{0,18}$'
 or coalesce(p_fact_revision,'') !~ '^[0-9a-f]{64}$' or coalesce(p_identity_revision,'') !~ '^[0-9a-f]{64}$'
 or p_review_event is null or p_review_event<=0 or p_expected_approval is null or p_expected_approval<0
 or coalesce(p_decision,'') not in ('approved','revoked')
 or coalesce(length(btrim(p_document)),0) not between 1 and 500 or coalesce(length(btrim(p_locator)),0) not between 1 and 500
 or coalesce(length(btrim(p_reason)),0) not between 1 and 2000 then raise exception 'Decisión inválida' using errcode='22023';end if;
 -- Same lock as the review writer. Review and approval of one observation cannot race.
 perform pg_advisory_xact_lock(hashtextextended('catalog-review-v1:'||p_source||':'||p_id,0));
 select * into o from private.catalog_review_observations_v1 where source=p_source and observation_id=p_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002';end if;
 select * into r from private.catalog_review_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into a from private.catalog_approval_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 if o.fact_revision is distinct from p_fact_revision or o.identity_revision is distinct from p_identity_revision
 or r.id is distinct from p_review_event or coalesce(a.id,0)<>p_expected_approval then raise exception 'Evidencia modificada: recargar' using errcode='40001';end if;
 if p_decision='revoked' then
  if a.id is null or a.decision<>'approved' then raise exception 'No hay aprobación que revocar' using errcode='22023';end if;
 else
  if r.decision is distinct from 'reviewed' or r.fact_revision is distinct from o.fact_revision or r.identity_revision is distinct from o.identity_revision
  or not coalesce(private.catalog_review_evidence_shape_v1(r.evidence,'reviewed'),false)
  or o.source_eligible is distinct from true or o.observation_date is null or o.observation_date>today or o.commercial_identity is null
  or jsonb_typeof(o.fact->'net') is distinct from 'number' or (o.fact->>'net')::numeric<=0
  or (p_source='offer' and (r.evidence->>'unit' is distinct from o.fact->>'unit' or o.fact->>'valid_until' is null or (o.fact->>'valid_until')::date<today))
  then raise exception 'No existe revisión documental vigente y elegible' using errcode='22023';end if;
  if exists(select 1 from private.catalog_review_observations_v1 s where s.source=o.source and s.commercial_identity=o.commercial_identity and (s.observation_date is null or (s.observation_id<>o.observation_id and s.observation_date>=o.observation_date and s.observation_date<=today))) then raise exception 'No es una observación última inequívoca' using errcode='22023';end if;
  if not exists(select 1 from private.catalog_review_candidates_v1 c where c.subcategory=r.evidence->>'subcategory' and c.browse_value is not null and c.profile_state in ('incompleto','perfil_minimo_completo') and (case when c.source='compra' then 'purchase' else 'offer' end)=o.source and (case when c.source='compra' then 'commercial:'||c.id else c.id end)=o.commercial_identity) then raise exception 'Candidato no navegable o categoría discordante' using errcode='22023';end if;
 end if;
 insert into private.catalog_approval_events_v1(source,observation_id,commercial_identity,fact_revision,identity_revision,review_event_id,previous_event_id,decision,document,locator,reason,approver)
 values(o.source,o.observation_id,o.commercial_identity,o.fact_revision,o.identity_revision,r.id,a.id,p_decision,btrim(p_document),btrim(p_locator),btrim(p_reason),auth.uid()) returning id into new_id;
 return jsonb_build_object('approval_id',new_id::text,'decision',p_decision,'estimate_ready',false);
end $$;
revoke all on function private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;
grant execute on function private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) to authenticated;
create function public.catalog_approval_append_v1(p_source text,p_id text,p_fact_revision text,p_identity_revision text,p_review_event bigint,p_expected_approval bigint,p_decision text,p_document text,p_locator text,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$select private.catalog_approval_append_v1(p_source,p_id,p_fact_revision,p_identity_revision,p_review_event,p_expected_approval,p_decision,p_document,p_locator,p_reason)$$;
revoke all on function public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;
grant execute on function public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) to authenticated;



-- SOURCE scripts/catalog_range_r06e.sql / blob 510e65451f37f09f115b3024186c840c2a3a8328
-- R06E: server-calculated preview ranges from a single statement snapshot.
-- No price range published while gates are off. No client-supplied prices or identity lists.

create function private.catalog_numeric_stats_v1(p_values numeric[]) returns jsonb
language sql immutable set search_path='' as $$
 with sorted as (select array_agg(v order by v) a,count(*)::integer n from unnest(p_values) v where v is not null)
 select case when n=0 then null else jsonb_build_object('count',n,'min',a[1],'median',(a[(n+1)/2]+a[(n+2)/2])/2,'max',a[n]) end from sorted
$$;
revoke all on function private.catalog_numeric_stats_v1(numeric[]) from public,anon,authenticated;

create function private.catalog_range_preview_v1(p_subcategory text,p_query jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare today date:=(statement_timestamp() at time zone 'Europe/Madrid')::date;
 keys text[]; attrs jsonb; k text; v jsonb; qty numeric; age_days integer; unit text; brand text; answer jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if not exists(select 1 from private.catalog_release_gate_v1 where singleton and approvals_enabled and ranges_enabled) then
  return jsonb_build_object('status','hold_disabled','purchase',null,'offer',null,'estimate_ready',false);
 end if;
 keys:=private.catalog_profile_fields_v1(p_subcategory);
 if keys is null or jsonb_typeof(p_query) is distinct from 'object' or octet_length(p_query::text)>10000 then raise exception 'Consulta inválida' using errcode='22023';end if;
 if exists(select 1 from jsonb_object_keys(p_query) x(key) where x.key not in ('brand','unit','quantity','asOf','ageDays','attributes')) then raise exception 'Filtro desconocido' using errcode='22023';end if;
 -- Current-date previews only. Historical approval reconstruction is not promised.
 if p_query->>'asOf' is distinct from to_char(today,'YYYY-MM-DD') then raise exception 'Solo consulta a fecha actual' using errcode='22023';end if;
 unit:=p_query->>'unit';brand:=p_query->>'brand';
 if coalesce(unit,'') not in ('ud','m','kg','rollo 5 m','perfil 2 m')
 or (brand is not null and (jsonb_typeof(p_query->'brand') is distinct from 'string' or length(btrim(brand)) not between 1 and 200))
 or jsonb_typeof(p_query->'quantity') is distinct from 'number'
 or jsonb_typeof(p_query->'ageDays') is distinct from 'number'
 or coalesce(p_query->>'ageDays','') !~ '^[0-9]{1,4}$' then raise exception 'Unidad, cantidad y antigüedad requeridas' using errcode='22023';end if;
 qty:=(p_query->>'quantity')::numeric;age_days:=(p_query->>'ageDays')::integer;
 if qty<=0 or age_days not between 1 and 3650 then raise exception 'Cantidad o antigüedad inválida' using errcode='22023';end if;
 attrs:=p_query->'attributes';
 if jsonb_typeof(attrs) is distinct from 'object' then raise exception 'Perfil completo requerido' using errcode='22023';end if;
 foreach k in array keys loop
  if not coalesce(private.catalog_attribute_valid_v1(k,attrs->k),false) then raise exception 'Falta atributo comparable: %',k using errcode='22023';end if;
 end loop;
 if exists(select 1 from jsonb_object_keys(attrs) x(key) where not(x.key=any(keys))) then raise exception 'Atributo desconocido' using errcode='22023';end if;

 -- All observations in the finite classified candidate scope are read together. Never use a page
 -- supplied by the client, never filter away a newer blocked/undated observation before selection.
 with obs as materialized (select * from private.catalog_review_observations_v1),
 scope as materialized (
  select case when c.source='compra' then 'purchase' else 'offer' end source,
   case when c.source='compra' then 'commercial:'||c.id else c.id end ident
  from private.catalog_review_candidates_v1 c where c.subcategory=p_subcategory and c.browse_value is not null and c.profile_state in ('incompleto','perfil_minimo_completo')
 ), dates as (
  select s.source,s.ident,max(o.observation_date) filter(where o.observation_date<=today) latest,bool_or(o.observation_date is null) undated
  from scope s left join obs o on o.source=s.source and o.commercial_identity=s.ident group by s.source,s.ident
 ), latest as (
  select o.*,count(*) over(partition by o.source,o.commercial_identity) day_count
  from dates d join obs o on o.source=d.source and o.commercial_identity=d.ident and o.observation_date=d.latest where not d.undated
 ), current_review as (
  select l.*,r.id review_id,r.evidence,a.id approval_id,a.decided_at
  from latest l
  join lateral(select e.* from private.catalog_review_events_v1 e where e.source=l.source and e.observation_id=l.observation_id order by e.id desc limit 1) r on true
  join lateral(select a0.* from private.catalog_approval_events_v1 a0 where a0.source=l.source and a0.observation_id=l.observation_id order by a0.id desc limit 1) a on true
  where l.day_count=1 and l.source_eligible and r.decision='reviewed' and a.decision='approved'
   and r.fact_revision=l.fact_revision and r.identity_revision=l.identity_revision
   and a.fact_revision=l.fact_revision and a.identity_revision=l.identity_revision and a.review_event_id=r.id
   and a.commercial_identity=l.commercial_identity and a.policy_version='R06E-v1'
   and private.catalog_review_evidence_shape_v1(r.evidence,'reviewed')
   and r.evidence->>'subcategory'=p_subcategory and r.evidence->>'unit'=unit
   and (brand is null or upper(btrim(r.evidence->>'manufacturer'))=upper(btrim(brand)))
   and (l.source<>'purchase' or today-l.observation_date<=age_days)
   and (l.source<>'offer' or (r.evidence->>'unit'=l.fact->>'unit' and (l.fact->>'valid_until')::date>=today))
   and case r.evidence->'quantityRule'->>'kind' when 'unrestricted' then true when 'exact' then qty=(r.evidence->'quantityRule'->>'exact')::numeric when 'range' then qty between (r.evidence->'quantityRule'->>'min')::numeric and (r.evidence->'quantityRule'->>'max')::numeric else false end
   and not exists(select 1 from jsonb_each(attrs) f where case when jsonb_typeof(f.value)='number' then (r.evidence->'attributes'->f.key) is distinct from f.value else upper(btrim(r.evidence->'attributes'->>f.key)) is distinct from upper(btrim(f.value #>> '{}')) end)
   and jsonb_typeof(l.fact->'net')='number' and (l.fact->>'net')::numeric>0
   and (l.source<>'offer' or (jsonb_typeof(l.fact->'raee')='number' and (l.fact->>'raee')::numeric>=0))
   and ((l.source='purchase' and length(btrim(coalesce(l.fact->>'source_file','')))>0 and length(btrim(coalesce(l.fact->>'supplier','')))>0 and (l.fact->>'source_row' is not null or l.fact->>'line_number' is not null))
        or (l.source='offer' and jsonb_typeof(l.fact->'provenance')='array' and jsonb_array_length(l.fact->'provenance')>0))
 ), known_raw as (
  select o.source,o.commercial_identity ident,case when o.source='offer' then o.fact->>'brand' else o.fact->>'manufacturer' end maker,
   case when o.source='offer' then o.fact->>'reference' else o.fact->>'manufacturer_reference' end ref from obs o where o.commercial_identity is not null
  union all
  select e.source,e.commercial_identity,e.evidence->>'manufacturer',e.evidence->>'manufacturerReference' from private.catalog_review_events_v1 e where e.decision='reviewed'
 ), known as materialized (
  select distinct source,ident,upper(btrim(maker)) maker_key,upper(btrim(ref)) ref_key from known_raw where length(btrim(coalesce(maker,'')))>0 and length(btrim(coalesce(ref,'')))>0
 ), collision_products as (
  select source,maker_key,ref_key from known group by source,maker_key,ref_key having count(distinct ident)>1
 ), collision_identities as (
  select source,ident from known group by source,ident having count(*)>1
 ), matching as (
  select r.source,r.observation_id,r.commercial_identity,r.observation_date,r.review_id,r.approval_id,
   btrim(r.evidence->>'manufacturer') maker,btrim(r.evidence->>'manufacturerReference') ref,
   (r.fact->>'net')::numeric net,case when r.source='offer' then (r.fact->>'raee')::numeric end raee
  from current_review r
 ), accepted as materialized (
  select m.* from matching m where not exists(select 1 from collision_products p where p.source=m.source and p.maker_key=upper(m.maker) and p.ref_key=upper(m.ref))
   and not exists(select 1 from collision_identities i where i.source=m.source and i.ident=m.commercial_identity)
 ), counts as (
  select s.source,(select count(*) from scope x where x.source=s.source) scoped,
   (select count(*) from matching x where x.source=s.source) matching,
   (select count(*) from accepted x where x.source=s.source) accepted
  from (values('purchase'),('offer')) s(source)
 ), brand_stats as (
  select source,maker,jsonb_build_object('brand',maker,'sample',count(*),'net',private.catalog_numeric_stats_v1(array_agg(net)),
   'raee',private.catalog_numeric_stats_v1(array_agg(raee)), 'raee_unknown',count(*) filter(where raee is null),
   'net_plus_raee',case when count(raee)=count(*) then private.catalog_numeric_stats_v1(array_agg(net+raee)) end) summary
  from accepted group by source,maker
 ), summaries as (
  select c.source,jsonb_build_object('scope_count',c.scoped,'sample',c.accepted,
   'not_included',c.scoped-c.accepted,'known_collision_held',c.matching-c.accepted,
   'status',case when c.accepted=0 then 'no_evidence' when c.accepted=1 then 'single_price' else 'range' end,
   'net',private.catalog_numeric_stats_v1(array_agg(a.net) filter(where a.observation_id is not null)),
   'raee',private.catalog_numeric_stats_v1(array_agg(a.raee) filter(where a.observation_id is not null)),
   'raee_unknown',count(a.observation_id) filter(where a.raee is null),
   'net_plus_raee',case when count(a.observation_id)>0 and count(a.raee)=count(a.observation_id) then private.catalog_numeric_stats_v1(array_agg(a.net+a.raee)) end,
   'by_brand',coalesce((select jsonb_agg(b.summary order by b.maker) from brand_stats b where b.source=c.source),'[]'::jsonb),
   'trace',coalesce((select jsonb_agg(jsonb_build_object('observation_id',t.observation_id,'approval_id',t.approval_id::text,'review_event_id',t.review_id::text,'date',t.observation_date) order by t.observation_id collate "C") from (select * from accepted x where x.source=c.source order by x.observation_id collate "C" limit 100) t),'[]'::jsonb),
   'trace_truncated',c.accepted>100) summary
  from counts c left join accepted a on a.source=c.source group by c.source,c.scoped,c.matching,c.accepted
 )
 select jsonb_build_object('status',case when (select count(*) from accepted)=0 then 'no_evidence' else 'preview_only' end,
  'policy_version','R06E-v1','as_of',today,'scope','classified_candidate_universe_current_snapshot','purchase',(select summary from summaries where source='purchase'),
  'offer',(select summary from summaries where source='offer'),'estimate_ready',false) into answer;
 return answer;
end $$;
revoke all on function private.catalog_range_preview_v1(text,jsonb) from public,anon,authenticated;
grant execute on function private.catalog_range_preview_v1(text,jsonb) to authenticated;
create function public.catalog_range_preview_v1(p_subcategory text,p_query jsonb) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_range_preview_v1(p_subcategory,p_query)$$;
revoke all on function public.catalog_range_preview_v1(text,jsonb) from public,anon,authenticated;
grant execute on function public.catalog_range_preview_v1(text,jsonb) to authenticated;



-- SOURCE scripts/catalog_worklist_r06f.sql / blob 21bc27fe22636ba221fc9caeb8b49275f4775ce8
-- R06F review assistance. No bulk approval, no evidence auto-confirmation.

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



-- SOURCE scripts/catalog_onelec_r06f.sql / blob ff85c8cd0ebe736d8bb4b193d20bb36cd1eaf0a5
-- R06F periodic manual imports, same authenticated R03B importer. No scheduled writes.
-- The preflight compares both file hashes and exact normalized JSONB payload hash.

create function private.catalog_onelec_preflight_v1(p_batch jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare wh text;ph text;payload_hash text;b record;h jsonb;t jsonb;c jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if jsonb_typeof(p_batch) is distinct from 'object' or octet_length(p_batch::text)>4000000
 or upper(btrim(coalesce(p_batch->>'provider','')))<>'ON-ELEC'
 or coalesce(length(btrim(p_batch->>'filename')),0) not between 1 and 350
 or coalesce(p_batch->>'sha256','') !~ '^[0-9a-f]{64}$' or coalesce(p_batch->>'pdf_sha256','') !~ '^[0-9a-f]{64}$'
 or exists(select 1 from jsonb_object_keys(p_batch) x(k) where x.k not in ('provider','filename','sha256','pdf_sha256','history','conditions','control'))
 then raise exception 'Lote Onelec inválido' using errcode='22023';end if;
 wh:=p_batch->>'sha256';ph:=p_batch->>'pdf_sha256';h:=p_batch->'history';t:=p_batch->'conditions';c:=p_batch->'control';
 if jsonb_typeof(h) is distinct from 'array' or jsonb_typeof(t) is distinct from 'array' or jsonb_typeof(c) is distinct from 'array' then raise exception 'Estructura inválida' using errcode='22023';end if;
 if jsonb_array_length(h)+jsonb_array_length(t) not between 1 and 10000 or jsonb_array_length(c) not between 1 and 10000 then raise exception 'Tamaño inválido' using errcode='22023';end if;
 payload_hash:=encode(sha256(convert_to(jsonb_build_array(h,t,c)::text,'UTF8')),'hex');
 select id,payload_sha256 into b from public.catalog_offer_batches where provider='ON-ELEC' and workbook_sha256=wh and pdf_sha256=ph;
 return jsonb_build_object('status',case when b.id is null then 'new_batch' when b.payload_sha256=payload_hash then 'existing_batch' else 'hash_conflict' end,
 'history_rows',jsonb_array_length(h),'condition_rows',jsonb_array_length(t),'control_rows',jsonb_array_length(c),
 'payload_revision',encode(sha256(convert_to(p_batch::text,'UTF8')),'hex'),'estimate_ready',false);
end $$;
revoke all on function private.catalog_onelec_preflight_v1(jsonb) from public,anon,authenticated;
grant execute on function private.catalog_onelec_preflight_v1(jsonb) to authenticated;
create function public.catalog_onelec_preflight_v1(p_batch jsonb) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_onelec_preflight_v1(p_batch)$$;
revoke all on function public.catalog_onelec_preflight_v1(jsonb) from public,anon,authenticated;
grant execute on function public.catalog_onelec_preflight_v1(jsonb) to authenticated;

create function private.catalog_onelec_import_v1(p_batch jsonb,p_payload_revision text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p jsonb;r jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 p:=private.catalog_onelec_preflight_v1(p_batch);
 if p_payload_revision is distinct from p->>'payload_revision' or p->>'status'='hash_conflict' then raise exception 'Lote modificado o conflicto de huella' using errcode='40001';end if;
 -- Importer rechecks every row and serializes by provider; no preflight guarantees a new batch.
 r:=private.catalog_offer_import_v1(p_batch);
 if r->'estimate_ready' is distinct from '0'::jsonb then raise exception 'STOP: estimaciones activadas';end if;
 return jsonb_build_object('batch_id',r->>'batch_id','existing_batch',r->'existing_batch','new_facts',r->'new_facts','source_rows',r->'source_rows','estimate_ready',false);
end $$;
revoke all on function private.catalog_onelec_import_v1(jsonb,text) from public,anon,authenticated;
grant execute on function private.catalog_onelec_import_v1(jsonb,text) to authenticated;
create function public.catalog_onelec_import_v1(p_batch jsonb,p_payload_revision text) returns jsonb
language sql security invoker set search_path='' as $$select private.catalog_onelec_import_v1(p_batch,p_payload_revision)$$;
revoke all on function public.catalog_onelec_import_v1(jsonb,text) from public,anon,authenticated;
grant execute on function public.catalog_onelec_import_v1(jsonb,text) to authenticated;



do $$
declare b record;f record;
begin
 select * into b from catalog_r06f_source_baseline;
 if b.purchases is distinct from (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.order_lines_effective x)
 or b.batches is distinct from (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_batches x)
 or b.facts is distinct from (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_facts x)
 or b.sources is distinct from (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.batch_id,x.sheet,x.source_row),'[]'::jsonb)::text,'UTF8')),'hex') from public.catalog_offer_sources x)
 then raise exception 'STOP: source fingerprint changed';end if;
 if (select count(*) from private.catalog_release_gate_v1 where singleton and not approvals_enabled and not ranges_enabled)<>1 or
 (select count(*) from private.catalog_review_events_v1)<>0 or (select count(*) from private.catalog_approval_events_v1)<>0 or
 exists(select 1 from public.catalog_offer_latest_v1 where estimate_ready) then raise exception 'STOP: gate or ledger invariant';end if;
 if (select count(*) from pg_class where oid in ('private.catalog_release_gate_v1'::regclass,'private.catalog_review_events_v1'::regclass,'private.catalog_approval_events_v1'::regclass) and relrowsecurity)<>3 then raise exception 'STOP: private RLS';end if;
 if exists(select 1 from pg_class c cross join (values('anon'),('authenticated')) u(role_name)
 where c.oid in ('private.catalog_release_gate_v1'::regclass,'private.catalog_review_events_v1'::regclass,'private.catalog_approval_events_v1'::regclass,'private.catalog_review_observations_v1'::regclass,'private.catalog_review_candidates_v1'::regclass)
 and has_table_privilege(u.role_name,c.oid,'select,insert,update,delete,truncate,references,trigger')) then raise exception 'STOP: private direct privileges';end if;
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('private','public') and p.proname in ('catalog_review_get_v1','catalog_review_append_v1','catalog_candidates_page_v1','catalog_candidate_observations_v1','catalog_navigation_options_v1','catalog_review_search_v1','catalog_approval_get_v1','catalog_approval_append_v1','catalog_range_preview_v1','catalog_worklist_v1','catalog_onelec_preflight_v1','catalog_onelec_import_v1'))<>24 then raise exception 'STOP: incomplete RPC set';end if;
 for f in select p.oid,p.prosecdef,n.nspname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('private','public') and p.proname in ('catalog_review_get_v1','catalog_review_append_v1','catalog_candidates_page_v1','catalog_candidate_observations_v1','catalog_navigation_options_v1','catalog_review_search_v1','catalog_approval_get_v1','catalog_approval_append_v1','catalog_range_preview_v1','catalog_worklist_v1','catalog_onelec_preflight_v1','catalog_onelec_import_v1') loop
  if has_function_privilege('anon',f.oid,'execute') or not has_function_privilege('authenticated',f.oid,'execute') or (f.nspname='private')<>f.prosecdef then raise exception 'STOP: RPC permissions';end if;
 end loop;
end $$;
commit;
