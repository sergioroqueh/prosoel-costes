\set ON_ERROR_STOP on
-- Run only against an empty, disposable PostgreSQL >=15 cluster.
-- psql -X -v disposable=1 -f scripts/test_catalog_review_r05b_sql.sql
\if :{?disposable}
\else
\echo STOP: missing disposable opt-in
\quit
\endif
\if :disposable
\else
\echo STOP: disposable opt-in disabled
\quit
\endif
do $$
begin
 if exists(select 1 from pg_namespace where nspname in ('private','auth'))
 or exists(select 1 from pg_roles where rolname in ('anon','authenticated'))
 or exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p','v','m','f'))
 then raise exception 'STOP: requires disposable empty cluster'; end if;
end $$;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema private;
create table auth.users(id uuid primary key,email text not null);
create table public.app_users(email text primary key,active boolean not null,role text not null);
create table private.catalog_offer_pilot_users(user_id uuid primary key references auth.users);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function private.catalog_offer_pilot_v1() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from private.catalog_offer_pilot_users p join auth.users u on u.id=p.user_id join public.app_users a on lower(a.email)=lower(u.email) where p.user_id=auth.uid() and a.active and a.role='admin')
$$;
revoke all on function private.catalog_offer_pilot_v1() from public,anon,authenticated;
grant execute on function private.catalog_offer_pilot_v1() to authenticated;
grant usage on schema auth,private,public to authenticated;
grant usage on schema public to anon;
insert into auth.users values ('00000000-0000-0000-0000-000000000001','pilot@example.invalid'),('00000000-0000-0000-0000-000000000002','outsider@example.invalid');
insert into public.app_users values ('pilot@example.invalid',true,'admin'),('outsider@example.invalid',true,'admin');
insert into private.catalog_offer_pilot_users values ('00000000-0000-0000-0000-000000000001');
-- Minimal synthetic source schema; no production data.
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
create table public.catalog_offer_facts(id bigint primary key,kind text,provider text,brand text,reference text,unit text,offer_date date,valid_until date,offer_number text,identity_key text,fingerprint text,net numeric,raee numeric,fact jsonb);
create table public.catalog_offer_batches(id bigint primary key,filename text,workbook_sha256 text,pdf_sha256 text);
create table public.catalog_offer_sources(batch_id bigint,fact_id bigint,sheet text,source_row integer,raw_row jsonb);
insert into public.suppliers values(1,'SYNTHETIC SUPPLIER');
insert into public.orders values (1,1,'2026-12-10','ud','valid','SYNTHETIC ORDER','synthetic.xlsx',repeat('a',64)),(2,1,null,'ud','valid','UNDATED','synthetic.xlsx',repeat('b',64));
insert into public.commercial_items values (1,null,null,'pending',''),(2,null,null,'pending','');
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
 values(1,1,1,'SYNTHETIC 5W',20,10,true,5),(2,2,2,'UNDATED',20,10,true,6);
insert into public.catalog_offer_facts values(1,'price','TEST','TEST BRAND','0001','ud','2026-12-10','2027-01-01','O1','O-1',repeat('c',64),10,0.2,'{"description":"SYNTHETIC"}');
insert into public.catalog_offer_batches values(1,'synthetic.xlsx',repeat('d',64),repeat('e',64));
insert into public.catalog_offer_sources values(1,1,'Histórico',5,'[]');
\ir catalog_review_r05b_schema.sql
begin;
do $$
begin
 if has_table_privilege('authenticated','private.catalog_review_events_v1','select') or has_table_privilege('authenticated','private.catalog_review_events_v1','insert') or has_table_privilege('authenticated','private.catalog_review_observations_v1','select') then raise exception 'FAIL direct access'; end if;
 if has_function_privilege('anon','public.catalog_review_get_v1(text,text)','execute') or has_function_privilege('anon','public.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb)','execute') then raise exception 'FAIL anon grants'; end if;
 if not exists(select 1 from pg_class where oid='private.catalog_review_events_v1'::regclass and relrowsecurity) then raise exception 'FAIL RLS'; end if;
end $$;
set local role anon;
do $$ begin
 begin perform public.catalog_review_get_v1('purchase','1'); raise exception 'FAIL anon read'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_review_get_v1('purchase','1'); raise exception 'FAIL nonpilot read'; exception when insufficient_privilege then null; end;
 begin perform private.catalog_review_get_v1('purchase','1'); raise exception 'FAIL nonpilot private read'; exception when insufficient_privilege then null; end;
 begin perform public.catalog_review_append_v1('purchase','1',repeat('a',64),repeat('b',64),0,'draft','{}'); raise exception 'FAIL nonpilot write'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare r jsonb; obs jsonb; saved jsonb; event_id bigint; evidence jsonb;
begin
 r:=public.catalog_review_get_v1('purchase','1');obs:=r->'observation';
 if r->>'state'<>'pending' or r->>'latest_event_id'<>'0' or r->>'estimate_ready'<>'false' then raise exception 'FAIL initial state'; end if;
 saved:=public.catalog_review_append_v1('purchase','1',obs->>'fact_revision',obs->>'identity_revision',0,'draft','{}');
 event_id:=(saved->>'event_id')::bigint;
 if saved->>'estimate_ready'<>'false' then raise exception 'FAIL draft grants estimate'; end if;
 begin
  perform public.catalog_review_append_v1('purchase','1',obs->>'fact_revision',obs->>'identity_revision',0,'draft','{}');
  raise exception 'FAIL stale expected event';
 exception when serialization_failure then null; end;
 begin
  perform public.catalog_review_append_v1('purchase','1',repeat('0',64),obs->>'identity_revision',event_id,'draft','{}');
  raise exception 'FAIL stale evidence';
 exception when serialization_failure then null; end;
 begin
  perform public.catalog_review_append_v1('purchase','1',obs->>'fact_revision',obs->>'identity_revision',event_id,'reviewed','{}');
  raise exception 'FAIL missing review evidence';
 exception when invalid_parameter_value then null; end;
 begin
  perform public.catalog_review_append_v1('purchase','1',obs->>'fact_revision',obs->>'identity_revision',event_id,'draft','{"net":1}');
  raise exception 'FAIL client price';
 exception when invalid_parameter_value then null; end;
 evidence:='{"manufacturer":"TEST BRAND","manufacturerReference":"0001","subcategory":"downlight","attributes":{"power_w":5},"attributeEvidence":{"power_w":{"value":5,"document":"synthetic","locator":"1"}},"unit":"ud","quantityRule":{"kind":"exact","exact":20,"evidence":"synthetic"},"scope":"supply_only","restriction":"unrestricted","priceBasis":"net_ex_vat_ex_raee","confirmations":{"technical":true,"unit":true,"commercial":true,"comparability":true},"identityEvidence":{"document":"synthetic","locator":"1"},"commercialEvidence":{"document":"synthetic","locator":"1"}}';
 saved:=public.catalog_review_append_v1('purchase','1',obs->>'fact_revision',obs->>'identity_revision',event_id,'reviewed',evidence);
 r:=public.catalog_review_get_v1('purchase','1');
 if r->>'state'<>'reviewed' or jsonb_array_length(r->'history')<>2 or r->>'estimate_ready'<>'false' then raise exception 'FAIL history / reviewed gate'; end if;
 obs:=public.catalog_review_get_v1('purchase','2')->'observation';
 begin
  perform public.catalog_review_append_v1('purchase','2',obs->>'fact_revision',obs->>'identity_revision',0,'reviewed',evidence);
  raise exception 'FAIL undated source reviewed';
 exception when invalid_parameter_value then null; end;
end $$;
reset role;
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row) values(3,1,1,'NEW BLOCKED SIBLING',20,11,false,7);
set local role authenticated;
do $$ begin
 if public.catalog_review_get_v1('purchase','1')->>'state'<>'stale' then raise exception 'FAIL sibling invalidation'; end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from private.catalog_review_events_v1)<>2 then raise exception 'FAIL append-only history'; end if;
 if exists(select 1 from private.catalog_review_events_v1 where reviewer_id<>'00000000-0000-0000-0000-000000000001') then raise exception 'FAIL reviewer identity'; end if;
end $$;
rollback;
\echo PASS: isolated R05B ledger smoke test (synthetic)
-- Test cluster remains disposable; destroy the cluster after use.
