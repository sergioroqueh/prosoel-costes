-- R05B.1 candidate only. Do not execute in production without isolated validation.
-- Prerequisites: R03B existing pilot guard, order history and offer schema. No changes to either source.
begin;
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
commit;
