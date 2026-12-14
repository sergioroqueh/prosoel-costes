\set ON_ERROR_STOP on
-- Run ONLY against a disposable, empty local PG15+ cluster as its superuser.
-- Requires explicit -v disposable=1. Never point this at Supabase production.
\if :{?disposable}
\else
\echo STOP: missing disposable opt-in
\quit
\endif
\if :disposable
\else
\echo STOP: opt-in disabled
\quit
\endif
begin;
do $$
begin
 if exists(select 1 from pg_namespace where nspname in ('auth','private'))
 or exists(select 1 from pg_roles where rolname in ('anon','authenticated'))
 or exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p','v','m','f'))
 then raise exception 'STOP: not a disposable blank cluster'; end if;
end $$;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema private;
create table auth.users(id uuid primary key,email text not null);
create table public.app_users(email text primary key,active boolean not null,role text not null);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth,private,public to anon,authenticated;
insert into auth.users values ('00000000-0000-0000-0000-000000000001','pilot@example.invalid'),('00000000-0000-0000-0000-000000000002','other@example.invalid');
insert into public.app_users values ('pilot@example.invalid',true,'admin'),('other@example.invalid',true,'admin');
\ir catalog_offer_r03b_schema.sql
insert into private.catalog_offer_pilot_users values ('00000000-0000-0000-0000-000000000001');
-- All source rows synthetic. Use relative dates to avoid test-date dependency.
select set_config('test.batch',jsonb_build_object(
 'provider','TEST','filename','synthetic.xlsx','sha256',repeat('a',64),'pdf_sha256',repeat('b',64),
 'history',jsonb_build_array(jsonb_build_array('Iluminación','Downlights','TEST','0001','DOWNLIGHT 5 W','ud',1,10,0.2,0.3,8,8.3,7.99,8,0.01,current_date-1,current_date+30,'Actual','O1','1',null,'Sí',null,'synthetic.pdf')),
 'conditions',jsonb_build_array(jsonb_build_array('TEST',null,'Mecanismos',0.5,'Dto.','Consultar',current_date-1,null,'O1','1')),
 'control',jsonb_build_array(jsonb_build_array('O1',current_date-1,'TEST','1','1/1',1,1,current_date+30,null,null,null,null,'Cuadra',null))
 )::text,true);
set local role anon;
do $$ begin
 if has_table_privilege(current_user,'public.catalog_offer_facts','select') or has_table_privilege(current_user,'public.catalog_offer_latest_v1','select') or has_function_privilege(current_user,'public.catalog_offer_import_v1(jsonb)','execute') then raise exception 'FAIL anon privileges'; end if;
 begin
  perform public.catalog_offer_import_v1(current_setting('test.batch')::jsonb);
  raise exception 'FAIL anon import';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare b jsonb:=current_setting('test.batch')::jsonb; r jsonb; n bigint;
begin
 r:=public.catalog_offer_import_v1(b);
 if (r->>'new_facts')::int<>2 or (r->>'source_rows')::int<>2 then raise exception 'FAIL first import'; end if;
 r:=public.catalog_offer_import_v1(b);
 if not (r->>'existing_batch')::boolean or (r->>'new_facts')::int<>0 then raise exception 'FAIL idempotency'; end if;
 -- New XLSX hash, same source facts: link new provenance, not duplicate facts.
 r:=public.catalog_offer_import_v1(jsonb_set(b,'{sha256}',to_jsonb(repeat('c',64))));
 if (r->>'new_facts')::int<>0 or (r->>'source_rows')::int<>2 then raise exception 'FAIL cross-batch dedup'; end if;
 if (select count(*) from public.catalog_offer_facts)<>2 or (select count(*) from public.catalog_offer_sources)<>4 then raise exception 'FAIL facts/links'; end if;
 if not exists(select 1 from public.catalog_offer_latest_v1 where reference='0001' and net=8 and raee=0.3 and not estimate_ready) then raise exception 'FAIL latest or estimate flag'; end if;
 -- Same source hash but modified payload must be rejected.
 begin
  perform public.catalog_offer_import_v1(jsonb_set(b,'{history,0,4}','"changed"'::jsonb));
  raise exception 'FAIL accepted modified payload';
 exception when raise_exception then
  if sqlerrm<>'Mismo archivo declarado con datos distintos' then raise; end if;
 end;
 -- Invalid second row after a valid first row: entire batch must roll back.
 select count(*) into n from public.catalog_offer_batches;
 begin
  perform public.catalog_offer_import_v1(jsonb_set(jsonb_set(b,'{sha256}',to_jsonb(repeat('d',64))),'{history}',(b->'history')||jsonb_build_array(jsonb_set(b->'history'->0,'{10}','99'::jsonb))));
  raise exception 'FAIL accepted invalid price';
 exception when raise_exception then
  if sqlerrm not like 'Cálculo incoherente%' then raise; end if;
 end;
 if (select count(*) from public.catalog_offer_batches)<>n or (select count(*) from public.catalog_offer_sources)<>4 then raise exception 'FAIL rollback'; end if;
 if has_table_privilege(current_user,'public.catalog_offer_facts','insert') or has_table_privilege(current_user,'public.catalog_offer_facts','update') or has_table_privilege(current_user,'public.catalog_offer_facts','delete') then raise exception 'FAIL direct write grants'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 if (select count(*) from public.catalog_offer_batches)<>0 or (select count(*) from public.catalog_offer_facts)<>0 or (select count(*) from public.catalog_offer_sources)<>0 or (select count(*) from public.catalog_offer_latest_v1)<>0 then raise exception 'FAIL nonpilot read'; end if;
 begin
  perform public.catalog_offer_import_v1(current_setting('test.batch')::jsonb);
  raise exception 'FAIL nonpilot import';
 exception when insufficient_privilege then null; end;
 begin
  perform private.catalog_offer_import_v1(current_setting('test.batch')::jsonb);
  raise exception 'FAIL nonpilot private import';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
\echo PASS: synthetic isolated SQL/RLS smoke test; all changes rolled back
