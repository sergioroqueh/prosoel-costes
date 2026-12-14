\set ON_ERROR_STOP on
-- Empty disposable cluster, actual R03B schema + synthetic orders. No production.
\ir test_catalog_offer_patch_setup.sql
create table public.suppliers(id bigint primary key,name text);
create table public.orders(id bigint primary key,supplier_id bigint,order_date date,unit_header text,validation_status text,order_reference text,source_filename text,source_sha256 text);
create table public.commercial_items(id bigint primary key,manufacturer text,manufacturer_reference text,match_status text,commercial_variant_key text);
create table public.materials(id bigint primary key,review_status text,attributes jsonb,base_unit text);
create table public.order_lines_effective(
 id bigint primary key,order_id bigint,commercial_item_id bigint,material_id bigint,
 supplier_reference text,description_original text,corrected_reference text,corrected_description text,
 quantity numeric,net_unit_price numeric,pvp numeric,discount_raw text,discount_components_raw jsonb,total_price numeric,
 line_kind text,line_kind_review_status text,price_validation_status text,line_excluded boolean,order_excluded boolean,
 line_review_revision integer,order_review_revision integer,source_row integer,line_number integer,usable_for_prices boolean
);
insert into public.suppliers values(1,'SYNTHETIC SUPPLIER');
insert into public.orders values (1,1,'2026-12-10','ud','valid','SYNTHETIC ORDER','synthetic.xlsx',repeat('a',64)),(2,1,null,'ud','valid','UNDATED','synthetic.xlsx',repeat('b',64));
insert into public.commercial_items values (1,null,null,'pending',''),(2,null,null,'pending','');
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
 values(1,1,1,'SYNTHETIC 5W',20,10,true,5),(2,2,2,'UNDATED',20,10,true,6);

begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.catalog_offer_import_v1(private.catalog_test_batch());
reset role;
commit;
-- Simulate old live arithmetic AFTER loading an existing offer.
do $$
declare ddl text;target regprocedure:='private.catalog_offer_import_v1(jsonb)'::regprocedure;
begin
 select pg_get_functiondef(target) into ddl;
 execute replace(ddl,'abs(diff-abs(printed-calculated))>0.011','abs(diff-(printed-calculated))>0.011');
end $$;
create temporary table before_source as select
 (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_batches x) batches,
 (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_facts x) facts,
 (select jsonb_agg(to_jsonb(x) order by batch_id,sheet,source_row) from public.catalog_offer_sources x) sources,
 (select jsonb_agg(to_jsonb(x) order by id) from public.order_lines_effective x) purchases;
\ir catalog_release_r06b.sql
do $$
declare b record;
begin
 select * into b from before_source;
 if b.batches is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_batches x)
 or b.facts is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_facts x)
 or b.sources is distinct from (select jsonb_agg(to_jsonb(x) order by batch_id,sheet,source_row) from public.catalog_offer_sources x)
 or b.purchases is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.order_lines_effective x) then raise exception 'FAIL release changed existing source';end if;
end $$;
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare r jsonb;o jsonb;begin
 r:=public.catalog_navigation_options_v1('downlight');
 if r->>'estimate_ready'<>'false' then raise exception 'FAIL options';end if;
 o:=public.catalog_review_get_v1('purchase','1')->'observation';
 r:=public.catalog_review_append_v1('purchase','1',o->>'fact_revision',o->>'identity_revision',0,'draft','{"notes":"synthetic"}');
 if r->>'estimate_ready'<>'false' then raise exception 'FAIL draft';end if;
end $$;
commit;
\ir catalog_disable_r06b.sql
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ begin
 begin perform public.catalog_review_get_v1('purchase','1');raise exception 'FAIL disable public';exception when insufficient_privilege then null;end;
 begin perform private.catalog_review_get_v1('purchase','1');raise exception 'FAIL disable private';exception when insufficient_privilege then null;end;
 if not has_function_privilege(current_user,'public.catalog_offer_import_v1(jsonb)','execute') then raise exception 'FAIL existing import disabled';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from private.catalog_review_events_v1)<>1 then raise exception 'FAIL lost review history';end if;
 if (select count(*) from public.catalog_offer_facts)<>2 then raise exception 'FAIL lost offer facts';end if;
end $$;
rollback;
\echo PASS: atomic release with existing source, reversible access shutdown, history preserved
