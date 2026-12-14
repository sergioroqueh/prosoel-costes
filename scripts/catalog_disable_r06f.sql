-- R06F operational shutdown, only after complete R06F installation and authorization.
-- No data deletion. Existing R03B import remains available to its original pilot.
begin;
set local lock_timeout='3s';
revoke execute on function public.catalog_onelec_import_v1(jsonb,text),private.catalog_onelec_import_v1(jsonb,text),public.catalog_onelec_preflight_v1(jsonb),private.catalog_onelec_preflight_v1(jsonb),public.catalog_worklist_v1(text,text,text,text,text,integer),private.catalog_worklist_v1(text,text,text,text,text,integer) from public,anon,authenticated;
-- SOURCE scripts/catalog_disable_r06e.sql / blob e82fd0129fc71bfa28021fce8def7e5e7dbc5291
-- R06E emergency shutdown, if separately authorized after installation.
-- Disable gates before revoking new RPCs; preserve all source/review/approval rows.

set local lock_timeout='3s';
update private.catalog_release_gate_v1 set ranges_enabled=false,approvals_enabled=false where singleton;
revoke execute on function public.catalog_range_preview_v1(text,jsonb),private.catalog_range_preview_v1(text,jsonb),public.catalog_approval_get_v1(text,text),private.catalog_approval_get_v1(text,text),public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text),private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;



-- SOURCE scripts/catalog_disable_r06d.sql / blob ce3f003cd18888953ea20795a11e15ac894d40c2
-- R06D operational access shutdown; no deletion, no history rewrite.
-- Run before R06B disable if R06D has been installed. Do not execute automatically.

set local lock_timeout='3s';
revoke execute on function public.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer),private.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) from public,anon,authenticated;



-- SOURCE scripts/catalog_disable_r06b.sql / blob a291df5ce2e9076048d44b25529dcbcfdbf5ef3b
-- Emergency reversible access shutdown. Preserves all source observations and all review events.
-- Does not remove R03B or revert corrected import arithmetic. Apply only if installed and explicitly authorized.

set local lock_timeout='3s';
revoke execute on function public.catalog_review_get_v1(text,text),public.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb),public.catalog_candidates_page_v1(text,text,jsonb,text,text,integer),public.catalog_candidate_observations_v1(text,text,text,integer),public.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
revoke execute on function private.catalog_review_get_v1(text,text),private.catalog_review_append_v1(text,text,text,text,bigint,text,jsonb),private.catalog_candidates_page_v1(text,text,jsonb,text,text,integer),private.catalog_candidate_observations_v1(text,text,text,integer),private.catalog_navigation_options_v1(text,text) from public,anon,authenticated;


commit;
