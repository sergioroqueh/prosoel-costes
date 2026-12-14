\set ON_ERROR_STOP on
-- Disposable synthetic cluster only. Existing smoke test verifies old base before new candidate.
\ir test_catalog_review_navigation_r05b2.sql
delete from public.order_lines_effective where id=3;
update public.orders set order_date=current_date-1 where id=1;
update public.catalog_offer_facts set offer_date=current_date-1,valid_until=current_date+30 where id=1;
\ir catalog_documentary_r06d.sql
begin;
select set_config('test.full_evidence',jsonb_build_object('manufacturer','TEST BRAND','manufacturerReference','0001','subcategory','downlight','unit','ud','scope','supply_only','restriction','unrestricted','priceBasis','net_ex_vat_ex_raee',
 'attributes','{"power_w":5,"lumens":450,"cct_k":4000,"ip":"IP44","mounting":"EMPOTRADO"}'::jsonb,
 'attributeEvidence',(select jsonb_object_agg(key,jsonb_build_object('value',value,'document','synthetic.pdf','locator','p1')) from jsonb_each('{"power_w":5,"lumens":450,"cct_k":4000,"ip":"IP44","mounting":"EMPOTRADO"}'::jsonb)),
 'identityEvidence','{"document":"synthetic.pdf","locator":"p1"}'::jsonb,
 'commercialEvidence','{"document":"synthetic.xlsx","locator":"row 1"}'::jsonb,
 'quantityRule','{"kind":"range","min":1,"max":20,"evidence":"synthetic row 1"}'::jsonb,
 'confirmations','{"technical":true,"unit":true,"commercial":true,"comparability":true}'::jsonb)::text,true);
select set_config('test.query',jsonb_build_object('brand','TEST BRAND','unit','ud','quantity',10,'asOf',(clock_timestamp() at time zone 'Europe/Madrid')::date,'ageDays',365,'attributes','{"power_w":5}'::jsonb)::text,true);
do $$ declare e jsonb:=current_setting('test.full_evidence')::jsonb;begin
 if not private.catalog_review_evidence_shape_v1(e,'reviewed') then raise exception 'FAIL valid documentary review';end if;
 if private.catalog_review_evidence_shape_v1(e #- '{attributes,lumens}','reviewed') then raise exception 'FAIL missing profile';end if;
 if private.catalog_review_evidence_shape_v1(e #- '{attributeEvidence,lumens}','reviewed') then raise exception 'FAIL missing evidence';end if;
 if private.catalog_review_evidence_shape_v1(jsonb_set(jsonb_set(e,'{attributes,power_w}','"5"'),'{attributeEvidence,power_w,value}','"5"'),'reviewed') then raise exception 'FAIL string numeric';end if;
 if private.catalog_review_evidence_shape_v1(jsonb_set(jsonb_set(e,'{attributes,power_w}','0'),'{attributeEvidence,power_w,value}','0'),'reviewed') then raise exception 'FAIL nonpositive';end if;
 if private.catalog_review_evidence_shape_v1(jsonb_set(e,'{attributeEvidence,power_w,document}','{}'),'reviewed') then raise exception 'FAIL nontext evidence';end if;
 if private.catalog_review_evidence_shape_v1(jsonb_set(e,'{restriction}','"restricted"'),'reviewed') then raise exception 'FAIL restricted';end if;
 if private.catalog_review_evidence_shape_v1(e||'{"net":1}','reviewed') then raise exception 'FAIL forged price';end if;
 if not private.catalog_review_evidence_shape_v1('{"notes":"draft"}','draft') then raise exception 'FAIL draft regression';end if;
 if has_function_privilege('anon','public.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer)','execute') then raise exception 'FAIL anon grants';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_review_search_v1('downlight',null,null,current_setting('test.query')::jsonb);raise exception 'FAIL outsider';exception when insufficient_privilege then null;end;
 begin perform private.catalog_review_search_v1('downlight',null,null,current_setting('test.query')::jsonb);raise exception 'FAIL private outsider';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare q jsonb:=current_setting('test.query')::jsonb;e jsonb:=current_setting('test.full_evidence')::jsonb;r jsonb;o jsonb;src text;
begin
 r:=public.catalog_review_search_v1('downlight',null,'5',q);
 if r->'items'<>'[]'::jsonb or r->>'estimate_ready'<>'false' then raise exception 'FAIL pending shown as reviewed';end if;
 foreach src in array array['purchase','offer'] loop
  o:=public.catalog_review_get_v1(src,'1')->'observation';
  r:=public.catalog_review_append_v1(src,'1',o->>'fact_revision',o->>'identity_revision',0,'reviewed',e);
  if r->>'estimate_ready'<>'false' or r->>'decision'<>'reviewed' then raise exception 'FAIL review approval';end if;
 end loop;
 r:=public.catalog_review_search_v1('downlight',null,'5',q,null,null,1);
 if jsonb_array_length(r->'items')<>1 or r->'next_cursor'='null'::jsonb or r->>'reviewed_only'<>'true' then raise exception 'FAIL filtered page';end if;
 r:=public.catalog_review_search_v1('downlight',null,'5',q,r->'next_cursor'->>'source',r->'next_cursor'->>'id',1);
 if jsonb_array_length(r->'items')<>1 or r->'next_cursor'<>'null'::jsonb then raise exception 'FAIL filtered cursor';end if;
 r:=public.catalog_review_search_v1('downlight',null,'5',q);
 if jsonb_array_length(r->'items')<>2 or exists(select 1 from jsonb_array_elements(r->'items') x where x ? 'net' or x ? 'fact' or x ? 'raee') then raise exception 'FAIL two sources / leak';end if;
 if public.catalog_review_search_v1('downlight','compra','5',q)->'items'->0->>'source'<>'compra' then raise exception 'FAIL source';end if;
 if public.catalog_review_search_v1('downlight',null,'5',jsonb_set(q,'{brand}','"OTHER"'))->'items'<>'[]'::jsonb then raise exception 'FAIL brand';end if;
 if public.catalog_review_search_v1('downlight',null,'5',jsonb_set(q,'{unit}','"m"'))->'items'<>'[]'::jsonb then raise exception 'FAIL unit';end if;
 if public.catalog_review_search_v1('downlight',null,'5',jsonb_set(q,'{quantity}','21'))->'items'<>'[]'::jsonb then raise exception 'FAIL quantity';end if;
 if public.catalog_review_search_v1('downlight',null,'5',jsonb_set(q,'{attributes,power_w}','50'))->'items'<>'[]'::jsonb then raise exception 'FAIL attribute';end if;
 begin perform public.catalog_review_search_v1('downlight',null,'5',jsonb_set(q,'{attributes,power_w}','"5"'));raise exception 'FAIL invalid filter type';exception when invalid_parameter_value then null;end;
end $$;
reset role;
-- New blocked sibling on the most recent date invalidates entire purchase identity.
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
values(3,1,1,'BLOCKED SYNTHETIC ROW',20,11,false,7);
-- Expiration and changed source revision invalidate offer review.
update public.catalog_offer_facts set valid_until=current_date-1 where id=1;
set local role authenticated;
do $$ begin
 if public.catalog_review_search_v1('downlight',null,'5',current_setting('test.query')::jsonb)->'items'<>'[]'::jsonb then raise exception 'FAIL stale / blocked latest';end if;
end $$;
reset role;
rollback;
\echo PASS: R06D documentary review, reviewed-only search, permissions, filters and stale evidence
