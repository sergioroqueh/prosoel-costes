-- R06E emergency shutdown, if separately authorized after installation.
-- Disable gates before revoking new RPCs; preserve all source/review/approval rows.
begin;
set local lock_timeout='3s';
update private.catalog_release_gate_v1 set ranges_enabled=false,approvals_enabled=false where singleton;
revoke execute on function public.catalog_range_preview_v1(text,jsonb),private.catalog_range_preview_v1(text,jsonb),public.catalog_approval_get_v1(text,text),private.catalog_approval_get_v1(text,text),public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text),private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;
commit;
