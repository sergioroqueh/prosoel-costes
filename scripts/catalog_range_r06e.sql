-- R06E: server-calculated preview ranges from a single statement snapshot.
-- No price range published while gates are off. No client-supplied prices or identity lists.
begin;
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
commit;
