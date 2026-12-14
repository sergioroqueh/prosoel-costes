-- R06F periodic manual imports, same authenticated R03B importer. No scheduled writes.
-- The preflight compares both file hashes and exact normalized JSONB payload hash.
begin;
create function private.catalog_onelec_preflight_v1(p_batch jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare wh text;ph text;payload_hash text;b record;h jsonb;t jsonb;c jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if jsonb_typeof(p_batch) is distinct from 'object' or octet_length(p_batch::text)>4000000
 or upper(btrim(coalesce(p_batch->>'provider','')))<>'ON-ELEC'
 or coalesce(length(btrim(p_batch->>'filename')),0) not between 1 and 350
 or coalesce(p_batch->>'sha256','') !~ '^[0-9a-f]{64}$' or coalesce(p_batch->>'pdf_sha256','') !~ '^[0-9a-f]{64}$'
 or exists(select 1 from jsonb_object_keys(p_batch) x(k) where x.k not in ('provider','filename','sha256','pdf_sha256','history','conditions','control'))
 then raise exception 'Lote Onelec inválido' using errcode='22023';end if;
 wh:=p_batch->>'sha256';ph:=p_batch->>'pdf_sha256';h:=p_batch->'history';t:=p_batch->'conditions';c:=p_batch->'control';
 if jsonb_typeof(h) is distinct from 'array' or jsonb_typeof(t) is distinct from 'array' or jsonb_typeof(c) is distinct from 'array' then raise exception 'Estructura inválida' using errcode='22023';end if;
 if jsonb_array_length(h)+jsonb_array_length(t) not between 1 and 10000 or jsonb_array_length(c) not between 1 and 10000 then raise exception 'Tamaño inválido' using errcode='22023';end if;
 payload_hash:=encode(sha256(convert_to(jsonb_build_array(h,t,c)::text,'UTF8')),'hex');
 select id,payload_sha256 into b from public.catalog_offer_batches where provider='ON-ELEC' and workbook_sha256=wh and pdf_sha256=ph;
 return jsonb_build_object('status',case when b.id is null then 'new_batch' when b.payload_sha256=payload_hash then 'existing_batch' else 'hash_conflict' end,
 'history_rows',jsonb_array_length(h),'condition_rows',jsonb_array_length(t),'control_rows',jsonb_array_length(c),
 'payload_revision',encode(sha256(convert_to(p_batch::text,'UTF8')),'hex'),'estimate_ready',false);
end $$;
revoke all on function private.catalog_onelec_preflight_v1(jsonb) from public,anon,authenticated;
grant execute on function private.catalog_onelec_preflight_v1(jsonb) to authenticated;
create function public.catalog_onelec_preflight_v1(p_batch jsonb) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_onelec_preflight_v1(p_batch)$$;
revoke all on function public.catalog_onelec_preflight_v1(jsonb) from public,anon,authenticated;
grant execute on function public.catalog_onelec_preflight_v1(jsonb) to authenticated;

create function private.catalog_onelec_import_v1(p_batch jsonb,p_payload_revision text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p jsonb;r jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 p:=private.catalog_onelec_preflight_v1(p_batch);
 if p_payload_revision is distinct from p->>'payload_revision' or p->>'status'='hash_conflict' then raise exception 'Lote modificado o conflicto de huella' using errcode='40001';end if;
 -- Importer rechecks every row and serializes by provider; no preflight guarantees a new batch.
 r:=private.catalog_offer_import_v1(p_batch);
 if r->'estimate_ready' is distinct from '0'::jsonb then raise exception 'STOP: estimaciones activadas';end if;
 return jsonb_build_object('batch_id',r->>'batch_id','existing_batch',r->'existing_batch','new_facts',r->'new_facts','source_rows',r->'source_rows','estimate_ready',false);
end $$;
revoke all on function private.catalog_onelec_import_v1(jsonb,text) from public,anon,authenticated;
grant execute on function private.catalog_onelec_import_v1(jsonb,text) to authenticated;
create function public.catalog_onelec_import_v1(p_batch jsonb,p_payload_revision text) returns jsonb
language sql security invoker set search_path='' as $$select private.catalog_onelec_import_v1(p_batch,p_payload_revision)$$;
revoke all on function public.catalog_onelec_import_v1(jsonb,text) from public,anon,authenticated;
grant execute on function public.catalog_onelec_import_v1(jsonb,text) to authenticated;
commit;
