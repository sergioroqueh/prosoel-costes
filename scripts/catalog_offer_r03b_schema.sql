-- R03B v1: independent commercial evidence; no writes to order history.
-- Empty pilot allowlist by default. Populate via verified administrative operation only.
create table private.catalog_offer_pilot_users (
 user_id uuid primary key references auth.users(id) on delete cascade
);
alter table private.catalog_offer_pilot_users enable row level security;
revoke all on private.catalog_offer_pilot_users from public,anon,authenticated;
create function private.catalog_offer_pilot_v1() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists (
 select 1 from private.catalog_offer_pilot_users p
 join auth.users u on u.id=p.user_id
 join public.app_users a on lower(a.email)=lower(u.email)
 where p.user_id=auth.uid() and a.active and a.role='admin')
$$;
revoke all on function private.catalog_offer_pilot_v1() from public,anon,authenticated;
grant execute on function private.catalog_offer_pilot_v1() to authenticated;

create table public.catalog_offer_batches (
 id bigint generated always as identity primary key,
 provider text not null check(length(provider) between 1 and 100),
 filename text not null check(length(filename) between 1 and 350),
 workbook_sha256 text not null check(workbook_sha256 ~ '^[0-9a-f]{64}$'),
 pdf_sha256 text not null check(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 payload_sha256 text not null check(payload_sha256 ~ '^[0-9a-f]{64}$'),
 imported_by uuid not null,
 imported_at timestamptz not null default now(),
 history_count integer not null check(history_count between 0 and 10000),
 condition_count integer not null check(condition_count between 0 and 10000),
 controls jsonb not null check(jsonb_typeof(controls)='array'),
 unique(provider,workbook_sha256,pdf_sha256)
);
create table public.catalog_offer_facts (
 id bigint generated always as identity primary key,
 kind text not null check(kind in ('price','condition')),
 provider text not null,
 brand text not null,
 reference text,
 unit text,
 offer_date date not null,
 valid_until date check(valid_until is null or valid_until>=offer_date),
 offer_number text not null,
 identity_key text not null,
 fingerprint text not null unique,
 net numeric,
 raee numeric,
 fact jsonb not null check(jsonb_typeof(fact)='object'),
 created_at timestamptz not null default now(),
 check((kind='price' and reference is not null and unit is not null and net>0 and raee>=0 and net is not null and raee is not null)
 or (kind='condition' and net is null and raee is null and unit is null))
);
create index catalog_offer_facts_identity_idx on public.catalog_offer_facts(identity_key,offer_date desc) where kind='price';
create table public.catalog_offer_sources (
 batch_id bigint not null references public.catalog_offer_batches(id) on delete restrict,
 sheet text not null check(sheet in ('Histórico','Condiciones')),
 source_row integer not null check(source_row between 5 and 10004),
 fact_id bigint not null references public.catalog_offer_facts(id) on delete restrict,
 raw_row jsonb not null check(jsonb_typeof(raw_row)='array'),
 primary key(batch_id,sheet,source_row)
);
create index catalog_offer_sources_fact_idx on public.catalog_offer_sources(fact_id);
alter table public.catalog_offer_batches enable row level security;
alter table public.catalog_offer_facts enable row level security;
alter table public.catalog_offer_sources enable row level security;
revoke all on public.catalog_offer_batches,public.catalog_offer_facts,public.catalog_offer_sources from public,anon,authenticated;
grant select on public.catalog_offer_batches,public.catalog_offer_facts,public.catalog_offer_sources to authenticated;
create policy catalog_offer_batches_pilot_select on public.catalog_offer_batches for select to authenticated using ((select private.catalog_offer_pilot_v1()));
create policy catalog_offer_facts_pilot_select on public.catalog_offer_facts for select to authenticated using ((select private.catalog_offer_pilot_v1()));
create policy catalog_offer_sources_pilot_select on public.catalog_offer_sources for select to authenticated using ((select private.catalog_offer_pilot_v1()));

create view public.catalog_offer_latest_v1 with (security_invoker=true) as
select q.*, case when valid_until is null then 'unknown'
 when valid_until < (now() at time zone 'Europe/Madrid')::date then 'expired'
 else 'current' end validity,
 count(*) over(partition by identity_key) alternatives_on_latest_date,
 false as estimate_ready
from (
 select f.*,dense_rank() over(partition by identity_key order by offer_date desc) as date_rank
 from public.catalog_offer_facts f where kind='price' and offer_date <= (now() at time zone 'Europe/Madrid')::date
) q where date_rank=1;
revoke all on public.catalog_offer_latest_v1 from public,anon,authenticated;
grant select on public.catalog_offer_latest_v1 to authenticated;

-- Importer is private, with a second explicit permission check. The public RPC is invoker.
-- Dates and amounts recalculated from rows; no trusted client ids, flags, or approved status.
create function private.catalog_offer_import_v1(p_batch jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 provider_name text; file_name text; wh text; ph text; payload_hash text;
 bid bigint; old_hash text; hist jsonb; terms jsonb; ctrls jsonb;
 r jsonb; c jsonb; source_no integer; sh text; k text;
 brand_name text; ref text; u text; dt date; expiry date; offer text; cond text;
 qty numeric; gross numeric; disc numeric; fee numeric; price numeric;
 total numeric; printed numeric; calculated numeric; diff numeric;
 fact_data jsonb; identity_hash text; fact_hash text; fid bigint;
 inserted integer:=0; linked integer:=0; control_matches integer;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if p_batch is null or jsonb_typeof(p_batch)<>'object' or octet_length(p_batch::text)>4000000 then raise exception 'Lote inválido'; end if;
 provider_name:=upper(btrim(p_batch->>'provider')); file_name:=btrim(p_batch->>'filename'); wh:=p_batch->>'sha256'; ph:=p_batch->>'pdf_sha256';
 hist:=p_batch->'history'; terms:=p_batch->'conditions'; ctrls:=p_batch->'control';
 if coalesce(length(provider_name),0) not between 1 and 100 or coalesce(length(file_name),0) not between 1 and 350
 or wh is null or wh !~ '^[0-9a-f]{64}$' or ph is null or ph !~ '^[0-9a-f]{64}$'
 or jsonb_typeof(hist) is distinct from 'array' or jsonb_typeof(terms) is distinct from 'array' or jsonb_typeof(ctrls) is distinct from 'array'
 then raise exception 'Identidad o estructura de lote inválida'; end if;
 if jsonb_array_length(hist)+jsonb_array_length(terms) not between 1 and 10000 or jsonb_array_length(ctrls) not between 1 and 10000 then raise exception 'Tamaño de lote inválido'; end if;
 for c in select value from jsonb_array_elements(ctrls) loop
  if jsonb_typeof(c)<>'array' or jsonb_array_length(c)<>14 or coalesce(length(btrim(c->>0)),0) not between 1 and 100
   or coalesce(c->>1,'') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(length(btrim(c->>12)),0)=0
  then raise exception 'Control documental inválido'; end if;
  perform (c->>1)::date;
 end loop;
 if exists(select 1 from jsonb_array_elements(ctrls) x group by btrim(x->>0),x->>1 having count(*)>1) then raise exception 'Control documental duplicado'; end if;
 payload_hash:=encode(sha256(convert_to(jsonb_build_array(hist,terms,ctrls)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('catalog-offers-v1:'||provider_name,0));
 select id,payload_sha256 into bid,old_hash from public.catalog_offer_batches where provider=provider_name and workbook_sha256=wh and pdf_sha256=ph;
 if found then
  if old_hash<>payload_hash then raise exception 'Mismo archivo declarado con datos distintos'; end if;
  return jsonb_build_object('batch_id',bid,'existing_batch',true,'new_facts',0,'source_rows',0,'estimate_ready',0);
 end if;
 insert into public.catalog_offer_batches(provider,filename,workbook_sha256,pdf_sha256,payload_sha256,imported_by,history_count,condition_count,controls)
 values(provider_name,file_name,wh,ph,payload_hash,auth.uid(),jsonb_array_length(hist),jsonb_array_length(terms),ctrls) returning id into bid;
 for sh,r,source_no in
  select 'Histórico',value,ordinality::integer+4 from jsonb_array_elements(hist) with ordinality
  union all
  select 'Condiciones',value,ordinality::integer+4 from jsonb_array_elements(terms) with ordinality
 loop
  if jsonb_typeof(r)<>'array' or jsonb_array_length(r)<>(case when sh='Histórico' then 24 else 10 end) then raise exception 'Fila % inválida',source_no; end if;
  if exists(select 1 from jsonb_array_elements(r) x where jsonb_typeof(x) not in ('string','number','null') or length(x#>>'{}')>4000) then raise exception 'Campo inválido en fila %',source_no; end if;
  if sh='Histórico' then
   k:='price'; brand_name:=upper(btrim(r->>2)); ref:=upper(btrim(r->>3)); u:=btrim(r->>5);
   offer:=btrim(r->>18); cond:=coalesce(btrim(r->>20),'');
   if coalesce(length(ref),0) not between 1 and 200 or coalesce(length(btrim(r->>4)),0)=0
    or coalesce(length(btrim(r->>0)),0)=0 or coalesce(length(btrim(r->>1)),0)=0
    or u is null or u not in ('ud','m','rollo 5 m','perfil 2 m') or coalesce(length(btrim(r->>19)),0)=0
    or coalesce(length(btrim(r->>23)),0)=0 or coalesce(r->>15,'') !~ '^\d{4}-\d{2}-\d{2}$'
    or (nullif(r->>16,'') is not null and r->>16 !~ '^\d{4}-\d{2}-\d{2}$')
   then raise exception 'Identidad, unidad o fuente inválida en fila %',source_no; end if;
   if exists(select 1 from generate_series(6,14) i where coalesce(r->>i,'') !~ '^-?[0-9]{1,14}(\.[0-9]{1,10})?$') then raise exception 'Importe inválido en fila %',source_no; end if;
   dt:=(r->>15)::date; expiry:=nullif(r->>16,'')::date;
   qty:=(r->>6)::numeric;gross:=(r->>7)::numeric;disc:=(r->>8)::numeric;fee:=(r->>9)::numeric;
   price:=(r->>10)::numeric;total:=(r->>11)::numeric;printed:=(r->>12)::numeric;calculated:=(r->>13)::numeric;diff:=(r->>14)::numeric;
   if qty<=0 or gross<=0 or price<=0 or disc<0 or disc>=1 or fee<0 or printed<0 or calculated<0
    or abs(price-gross*(1-disc))>0.000001 or abs(total-price-fee)>0.000001
    or abs(calculated-qty*price)>0.011 or abs(diff-abs(printed-calculated))>0.011
   then raise exception 'Cálculo incoherente en fila %',source_no; end if;
   fact_data:=jsonb_build_object('provider',provider_name,'brand',brand_name,'reference',ref,'unit',u,'date',dt,'valid_until',expiry,'offer',offer,'description',btrim(r->>4),'quantity',trim_scale(qty),'gross',trim_scale(gross),'discount',trim_scale(disc),'raee',trim_scale(fee),'net',trim_scale(price),'printed',trim_scale(printed),'condition',cond);
   identity_hash:=encode(sha256(convert_to(jsonb_build_array(provider_name,brand_name,ref,u)::text,'UTF8')),'hex');
  else
   k:='condition';brand_name:=upper(btrim(r->>0));ref:=nullif(upper(btrim(r->>1)),'');u:=null;price:=null;fee:=null;
   offer:=btrim(r->>8);cond:=coalesce(btrim(r->>5),'');
   if coalesce(length(btrim(r->>2)),0)=0 or coalesce(length(btrim(r->>4)),0)=0 or coalesce(length(btrim(r->>9)),0)=0
    or coalesce(r->>6,'') !~ '^\d{4}-\d{2}-\d{2}$'
    or (nullif(r->>7,'') is not null and r->>7 !~ '^\d{4}-\d{2}-\d{2}$')
    or (nullif(r->>3,'') is not null and r->>3 !~ '^[0-9]{1,2}(\.[0-9]{1,10})?$')
   then raise exception 'Condición inválida en fila %',source_no; end if;
   dt:=(r->>6)::date;expiry:=nullif(r->>7,'')::date;disc:=nullif(r->>3,'')::numeric;
   if disc is not null and (disc<0 or disc>=1) then raise exception 'Descuento inválido';end if;
   fact_data:=jsonb_build_object('provider',provider_name,'brand',brand_name,'reference',ref,'date',dt,'valid_until',expiry,'offer',offer,'family',btrim(r->>2),'discount',trim_scale(disc),'type',btrim(r->>4),'condition',cond);
   identity_hash:=encode(sha256(convert_to(jsonb_build_array(provider_name,brand_name,ref,btrim(r->>2))::text,'UTF8')),'hex');
  end if;
  if coalesce(length(brand_name),0) not between 1 and 200 or coalesce(length(offer),0) not between 1 and 100 or expiry<dt then raise exception 'Marca, oferta o fecha inválida en fila %',source_no;end if;
  select count(*) into control_matches from jsonb_array_elements(ctrls) x where btrim(x->>0)=offer and (x->>1)::date=dt;
  if control_matches<>1 then raise exception 'Oferta sin control documental único en fila %',source_no;end if;
  fact_hash:=encode(sha256(convert_to(jsonb_build_array(k,fact_data)::text,'UTF8')),'hex');
  insert into public.catalog_offer_facts(kind,provider,brand,reference,unit,offer_date,valid_until,offer_number,identity_key,fingerprint,net,raee,fact)
  values(k,provider_name,brand_name,ref,u,dt,expiry,offer,identity_hash,fact_hash,price,fee,fact_data)
  on conflict(fingerprint) do nothing returning id into fid;
  if found then inserted:=inserted+1; else
   select id into strict fid from public.catalog_offer_facts where fingerprint=fact_hash and fact=fact_data and kind=k;
  end if;
  insert into public.catalog_offer_sources(batch_id,sheet,source_row,fact_id,raw_row) values(bid,sh,source_no,fid,r);
  linked:=linked+1;
 end loop;
 return jsonb_build_object('batch_id',bid,'existing_batch',false,'new_facts',inserted,'source_rows',linked,'estimate_ready',0);
end; $$;
revoke all on function private.catalog_offer_import_v1(jsonb) from public,anon,authenticated;
grant execute on function private.catalog_offer_import_v1(jsonb) to authenticated;
create function public.catalog_offer_import_v1(p_batch jsonb) returns jsonb
language sql security invoker set search_path='' as $$select private.catalog_offer_import_v1(p_batch)$$;
revoke all on function public.catalog_offer_import_v1(jsonb) from public,anon,authenticated;
grant execute on function public.catalog_offer_import_v1(jsonb) to authenticated;
