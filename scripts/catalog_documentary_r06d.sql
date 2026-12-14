-- R06D candidate, install only after R06B and verified backup. No source changes and no approval.
begin;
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
commit;
