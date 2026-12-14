\set ON_ERROR_STOP on
\ir test_catalog_review_navigation_r05b2.sql
\ir catalog_navigation_options_r06b.sql
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_navigation_options_v1('downlight');raise exception 'FAIL outsider';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare r jsonb;begin
 r:=public.catalog_navigation_options_v1('downlight');
 if r->>'estimate_ready'<>'false' or r->>'truncated'<>'false' or jsonb_array_length(r->'items')<>1 or r->'items'->0->'browse_value'<>'5'::jsonb or r->'items'->0->>'candidate_count'<>'2' then raise exception 'FAIL options';end if;
 r:=public.catalog_navigation_options_v1('downlight','compra');
 if r->'items'->0->>'candidate_count'<>'1' then raise exception 'FAIL source';end if;
 r:=public.catalog_navigation_options_v1('tierra');
 if r->'items'<>'[]'::jsonb then raise exception 'FAIL empty';end if;
 begin perform public.catalog_navigation_options_v1('unknown');raise exception 'FAIL invalid category';exception when invalid_parameter_value then null;end;
end $$;
reset role;
do $$ begin
 if has_function_privilege('anon','public.catalog_navigation_options_v1(text,text)','execute') then raise exception 'FAIL anon privileges';end if;
end $$;
rollback;
\echo PASS: private typed parameter options
