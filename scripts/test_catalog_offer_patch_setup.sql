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
-- Fresh disposable test cluster, now install a simulated pre-patch importer.
do $$
declare ddl text; target regprocedure:='private.catalog_offer_import_v1(jsonb)'::regprocedure;
begin
 select pg_get_functiondef(target) into ddl;
 if strpos(ddl,'abs(diff-abs(printed-calculated))>0.011')=0 then raise exception 'FAIL corrected baseline absent'; end if;
 execute replace(ddl,'abs(diff-abs(printed-calculated))>0.011','abs(diff-(printed-calculated))>0.011');
end $$;
create function private.catalog_test_batch() returns jsonb language sql stable as $$
 select jsonb_build_object(
 'provider','TEST','filename','synthetic.xlsx','sha256',repeat('a',64),'pdf_sha256',repeat('b',64),
 'history',jsonb_build_array(jsonb_build_array('Iluminación','Downlights','TEST','0001','DOWNLIGHT 5 W','ud',1,10,0.2,0.3,8,8.3,7.98,8,0.02,current_date-1,current_date+30,'Actual','O1','1',null,'Sí',null,'synthetic.pdf')),
 'conditions',jsonb_build_array(jsonb_build_array('TEST',null,'Mecanismos',0.5,'Dto.','Consultar',current_date-1,null,'O1','1')),
 'control',jsonb_build_array(jsonb_build_array('O1',current_date-1,'TEST','1','1/1',1,1,current_date+30,null,null,null,null,'Cuadra',null)))
$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ begin
 begin
 perform public.catalog_offer_import_v1(private.catalog_test_batch());
 raise exception 'FAIL signed rule accepted absolute rounding difference';
 exception when raise_exception then
 if sqlerrm not like 'Cálculo incoherente%' then raise; end if;
 end;
end $$;
reset role;
create temp table patch_before as select proowner,proacl,prosecdef,proconfig from pg_proc where oid='private.catalog_offer_import_v1(jsonb)'::regprocedure;
commit;
\ir catalog_offer_r03b_absolute_difference_patch.sql
-- Check idempotence of patch on an already corrected function.
\ir catalog_offer_r03b_absolute_difference_patch.sql
do $$
begin
 if exists(select 1 from patch_before b cross join pg_proc p where p.oid='private.catalog_offer_import_v1(jsonb)'::regprocedure and
 (b.proowner is distinct from p.proowner or b.proacl is distinct from p.proacl or b.prosecdef is distinct from p.prosecdef or b.proconfig is distinct from p.proconfig)) then raise exception 'FAIL changed function privileges'; end if;
 if strpos(pg_get_functiondef('private.catalog_offer_import_v1(jsonb)'::regprocedure),'abs(diff-abs(printed-calculated))>0.011')=0 then raise exception 'FAIL patch rule'; end if;
 if (select count(*) from public.catalog_offer_batches)<>0 then raise exception 'FAIL rejected source was persisted'; end if;
end $$;
\echo PASS: isolated incremental patch, old-rule rejection and preserved grants
