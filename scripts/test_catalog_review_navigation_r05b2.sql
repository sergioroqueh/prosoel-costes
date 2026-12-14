\set ON_ERROR_STOP on
-- Only in fresh disposable cluster. Reuses guarded synthetic ledger harness.
\ir test_catalog_review_r05b_sql.sql
update public.order_lines_effective set description_original='DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO' where id=1;
update public.catalog_offer_facts set identity_key=repeat('f',64),fact='{"description":"DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO"}' where id=1;
create view public.catalog_offer_latest_v1 as select * from public.catalog_offer_facts where kind='price';
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
values(3,1,1,'BLOCKED SYNTHETIC ROW',20,11,false,7);
\ir catalog_review_navigation_r05b2.sql
begin;
do $$ begin
 if has_table_privilege('authenticated','private.catalog_review_candidates_v1','select') then raise exception 'FAIL direct access'; end if;
 if has_function_privilege('anon','public.catalog_candidates_page_v1(text,text,jsonb,text,text,integer)','execute') then raise exception 'FAIL anon grants'; end if;
end $$;
set local role anon;
do $$ begin
 begin perform public.catalog_candidates_page_v1(); raise exception 'FAIL anon read'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_candidates_page_v1(); raise exception 'FAIL outsider'; exception when insufficient_privilege then null; end;
 begin perform private.catalog_candidates_page_v1(); raise exception 'FAIL private outsider'; exception when insufficient_privilege then null; end;
 begin perform public.catalog_candidate_observations_v1('compra','1'); raise exception 'FAIL locator outsider'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare a jsonb; b jsonb; c jsonb;
begin
 a:=public.catalog_candidates_page_v1(null,'downlight','5',null,null,1);
 if jsonb_array_length(a->'items')<>1 or a->'next_cursor'='null'::jsonb or a->>'estimate_ready'<>'false' then raise exception 'FAIL first page'; end if;
 b:=public.catalog_candidates_page_v1(null,'downlight','5',a->'next_cursor'->>'source',a->'next_cursor'->>'id',1);
 if jsonb_array_length(b->'items')<>1 or b->'next_cursor'<>'null'::jsonb or a->'items'->0->>'source'=b->'items'->0->>'source' then raise exception 'FAIL second page'; end if;
 if exists(select 1 from jsonb_array_elements(a->'items'||b->'items') x where x ? 'net' or x ? 'fact' or x ? 'raee') then raise exception 'FAIL raw price leak'; end if;
 a:=public.catalog_candidates_page_v1('compra','downlight','50');
 if jsonb_array_length(a->'items')<>0 then raise exception 'FAIL exact parameter'; end if;
 c:=public.catalog_candidate_observations_v1('compra','1');
 if jsonb_array_length(c->'items')<>2 or not exists(select 1 from jsonb_array_elements(c->'items') x where x->>'source_eligible'='false') then raise exception 'FAIL blocked row missing'; end if;
 if exists(select 1 from jsonb_array_elements(c->'items') x where x ? 'fact' or x ? 'net') then raise exception 'FAIL locator data leak'; end if;
 begin perform public.catalog_candidates_page_v1(null,null,null,null,null,101); raise exception 'FAIL invalid limit'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
rollback;
\echo PASS: isolated catalog navigation RPC smoke test
