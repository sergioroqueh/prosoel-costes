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
\ir catalog_release_r06f.sql
do $$ declare b record;begin
 select * into b from before_source;
 if b.batches is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_batches x)
 or b.facts is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.catalog_offer_facts x)
 or b.sources is distinct from (select jsonb_agg(to_jsonb(x) order by batch_id,sheet,source_row) from public.catalog_offer_sources x)
 or b.purchases is distinct from (select jsonb_agg(to_jsonb(x) order by id) from public.order_lines_effective x) then raise exception 'FAIL release changed source';end if;
 if exists(select 1 from private.catalog_release_gate_v1 where approvals_enabled or ranges_enabled) then raise exception 'FAIL gates';end if;
end $$;
-- Synthetic source updates only AFTER installation invariants.
update public.order_lines_effective set description_original='DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO' where id=1;
update public.orders set order_date=current_date-1 where id=1;
begin;
select set_config('test.onelec_batch',jsonb_set(jsonb_set(jsonb_set(jsonb_set(private.catalog_test_batch(),'{provider}','"ON-ELEC"'),'{sha256}',to_jsonb(repeat('c',64))),'{pdf_sha256}',to_jsonb(repeat('d',64))),'{history,0,4}','"DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO"')::text,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_worklist_v1('downlight');raise exception 'FAIL outsider worklist';exception when insufficient_privilege then null;end;
 begin perform private.catalog_onelec_preflight_v1(current_setting('test.onelec_batch')::jsonb);raise exception 'FAIL outsider preflight';exception when insufficient_privilege then null;end;
 begin perform public.catalog_onelec_import_v1(current_setting('test.onelec_batch')::jsonb,repeat('0',64));raise exception 'FAIL outsider import';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare q jsonb:=current_setting('test.onelec_batch')::jsonb;p jsonb;r jsonb;o jsonb;changed jsonb;other jsonb;
begin
 r:=public.catalog_range_preview_v1('downlight','{}');
 if r->>'status'<>'hold_disabled' or r->'purchase'<>'null'::jsonb then raise exception 'FAIL release range gate';end if;
 r:=public.catalog_worklist_v1('downlight','compra','first');
 if r->'counts'->>'first'<>'1' or jsonb_array_length(r->'items')<>1 or r->'items'->0->>'observation_id'<>'1'
 or r->'items'->0->'suggested_attributes'->'power_w'<>'5'::jsonb or r->'items'->0->'suggested_attributes'->'lumens'<>'450'::jsonb
 or r->'items'->0 ? 'net' or r->>'estimate_ready'<>'false' then raise exception 'FAIL grouped suggestions %',r;end if;
 o:=public.catalog_review_get_v1('purchase','1')->'observation';
 r:=public.catalog_review_append_v1('purchase','1',o->>'fact_revision',o->>'identity_revision',0,'draft','{"notes":"synthetic"}');
 if r->>'estimate_ready'<>'false' then raise exception 'FAIL draft';end if;
 p:=public.catalog_onelec_preflight_v1(q);
 if p->>'status'<>'new_batch' or p->>'history_rows'<>'1' or p->>'condition_rows'<>'1' or p->>'estimate_ready'<>'false' then raise exception 'FAIL preflight';end if;
 begin perform public.catalog_onelec_import_v1(jsonb_set(q,'{filename}','"changed.xlsx"'),p->>'payload_revision');raise exception 'FAIL changed payload';exception when serialization_failure then null;end;
 r:=public.catalog_onelec_import_v1(q,p->>'payload_revision');
 if r->>'new_facts'<>'2' or r->>'source_rows'<>'2' or r->>'existing_batch'<>'false' then raise exception 'FAIL new import %',r;end if;
 p:=public.catalog_onelec_preflight_v1(q);
 if p->>'status'<>'existing_batch' then raise exception 'FAIL same batch preflight';end if;
 r:=public.catalog_onelec_import_v1(q,p->>'payload_revision');
 if r->>'existing_batch'<>'true' or r->>'new_facts'<>'0' or r->>'source_rows'<>'0' then raise exception 'FAIL idempotent retry';end if;
 changed:=jsonb_set(q,'{history,0,4}','"OTHER DESCRIPTION"');
 p:=public.catalog_onelec_preflight_v1(changed);
 if p->>'status'<>'hash_conflict' then raise exception 'FAIL hash conflict';end if;
 begin perform public.catalog_onelec_import_v1(changed,p->>'payload_revision');raise exception 'FAIL conflict import';exception when serialization_failure then null;end;
 other:=jsonb_set(jsonb_set(q,'{sha256}',to_jsonb(repeat('e',64))),'{pdf_sha256}',to_jsonb(repeat('f',64)));
 p:=public.catalog_onelec_preflight_v1(other);
 r:=public.catalog_onelec_import_v1(other,p->>'payload_revision');
 if r->>'new_facts'<>'0' or r->>'source_rows'<>'2' or r->>'existing_batch'<>'false' then raise exception 'FAIL cross-batch fact dedup %',r;end if;
 r:=public.catalog_worklist_v1('downlight','oferta','all');
 if (r->'counts'->>'first')::int<1 then raise exception 'FAIL new offer in queue';end if;
end $$;
reset role;
-- Latest ambiguous/blocked sibling must not become a review shortcut.
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row) values(3,1,1,'BLOCKED SYNTHETIC ROW',20,11,false,7);
set local role authenticated;
do $$ declare r jsonb;begin
 r:=public.catalog_worklist_v1('downlight','compra','blocked');
 if r->'counts'->>'blocked'<>'1' or r->'items'->0->'observation_id'<>'null'::jsonb or r->'items'->0->'suggested_attributes'<>'{}'::jsonb then raise exception 'FAIL blocked shortcut';end if;
end $$;
reset role;
commit;
-- Independent shutdown preserves original importer and all new source/review rows.
\ir catalog_disable_r06f.sql
begin;
do $$ begin
 if (select count(*) from private.catalog_review_events_v1)<>1 or (select count(*) from public.catalog_offer_batches)<>3 or (select count(*) from public.catalog_offer_facts)<>4 or (select count(*) from public.catalog_offer_sources)<>6 then raise exception 'FAIL shutdown loses rows';end if;
 if exists(select 1 from private.catalog_release_gate_v1 where approvals_enabled or ranges_enabled) then raise exception 'FAIL shutdown gates';end if;
 if not has_function_privilege('authenticated','public.catalog_offer_import_v1(jsonb)','execute') or has_function_privilege('authenticated','public.catalog_onelec_import_v1(jsonb,text)','execute') or has_function_privilege('authenticated','private.catalog_worklist_v1(text,text,text,text,text,integer)','execute') or has_function_privilege('authenticated','public.catalog_review_get_v1(text,text)','execute') then raise exception 'FAIL shutdown ACL';end if;
end $$;
rollback;
\echo PASS: R06F consolidated installation, grouped assistance, repeated Onelec import, hash conflicts and non-destructive shutdown
