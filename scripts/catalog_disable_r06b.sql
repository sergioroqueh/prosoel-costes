-- Emergency reversible access shutdown. Preserves all source observations and all review events.
-- Does not remove R03B or revert corrected import arithmetic. Apply only if installed and explicitly authorized.
begin;
set local lock_timeout='3s';
revoke execute on function public.catalog_review_get_v1(text,text),public.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb),public.catalog_candidates_page_v1(text,text,jsonb,text,text,integer),public.catalog_candidate_observations_v1(text,text,text,integer),public.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
revoke execute on function private.catalog_review_get_v1(text,text),private.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb),private.catalog_candidates_page_v1(text,text,jsonb,text,text,integer),private.catalog_candidate_observations_v1(text,text,text,integer),private.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
commit;
