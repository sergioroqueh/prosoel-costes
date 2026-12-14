-- R06D operational access shutdown; no deletion, no history rewrite.
-- Run before R06B disable if R06D has been installed. Do not execute automatically.
begin;
set local lock_timeout='3s';
revoke execute on function public.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer),private.catalog_review_search_v1(text,text,jsonb,jsonb,text,text,integer) from public,anon,authenticated;
commit;
