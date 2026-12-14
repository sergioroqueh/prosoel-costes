-- Read-only recovery verification, run on the source immediately before/after dump
-- (quiet write window) and on the isolated restored database BEFORE R06F installation.
-- Compare JSON values, not row ordering of client output. Keep results private.
-- This verifies catalog source contents and selected app/auth invariants, not a full
-- disaster recovery of all Supabase-managed schemas, configuration or external services.
begin isolation level repeatable read read only;
set local timezone='UTC';
set local statement_timeout='120s';
with
p as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.order_lines_effective x),
o as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.orders x),
c as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.commercial_items x),
m as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.materials x),
s as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.suppliers x),
b as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.catalog_offer_batches x),
f as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.catalog_offer_facts x),
r as (select count(*) n,encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(x) order by x.batch_id,x.sheet,x.source_row),'[]'::jsonb)::text,'UTF8')),'hex') hash from public.catalog_offer_sources x)
select jsonb_build_object(
 'snapshot_version','R07A-v1',
 'postgres_major',current_setting('server_version_num')::integer/10000,
 'sources',jsonb_build_object('purchases',to_jsonb(p),'orders',to_jsonb(o),'commercial_items',to_jsonb(c),'materials',to_jsonb(m),'suppliers',to_jsonb(s),'batches',to_jsonb(b),'facts',to_jsonb(f),'provenance',to_jsonb(r)),
 'counts',jsonb_build_object('prices',(select count(*) from public.catalog_offer_facts where kind='price'),'conditions',(select count(*) from public.catalog_offer_facts where kind='condition'),'controls',(select coalesce(sum(jsonb_array_length(controls)),0) from public.catalog_offer_batches),'auth_users',(select count(*) from auth.users),'app_users',(select count(*) from public.app_users),'storage_objects',(select count(*) from storage.objects)),
 'permissions',jsonb_build_object('valid_pilots',(select count(*) from private.catalog_offer_pilot_users p0 join auth.users u on u.id=p0.user_id join public.app_users a on lower(a.email)=lower(u.email) where a.active and a.role='admin'),'private_usage',has_schema_privilege('authenticated','private','usage'),'pilot_guard',has_function_privilege('authenticated','private.catalog_offer_pilot_v1()','execute'),'anon_guard',has_function_privilege('anon','private.catalog_offer_pilot_v1()','execute'),'source_rls',(select bool_and(relrowsecurity) from pg_class where oid in ('public.catalog_offer_batches'::regclass,'public.catalog_offer_facts'::regclass,'public.catalog_offer_sources'::regclass))),
 'importer_definition_hash',encode(sha256(convert_to(pg_get_functiondef('private.catalog_offer_import_v1(jsonb)'::regprocedure),'UTF8')),'hex')
) snapshot from p,o,c,m,s,b,f,r;
rollback;
