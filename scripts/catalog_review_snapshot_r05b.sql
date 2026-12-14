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
