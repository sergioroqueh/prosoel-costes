-- R03B.2 candidate incremental patch for an EXISTING R03B schema.
-- Not applied. Run only after isolated regression tests and explicit approval.
-- Preserves all existing rows and function ownership/grants. Do not rerun base DDL.
begin;
do $patch$
declare
 target regprocedure:=to_regprocedure('private.catalog_offer_import_v1(jsonb)');
 ddl text;
 old_rule constant text:='abs(diff-(printed-calculated))>0.011';
 new_rule constant text:='abs(diff-abs(printed-calculated))>0.011';
begin
 if target is null then raise exception 'STOP: existing importer not found'; end if;
 select pg_get_functiondef(target) into ddl;
 if strpos(ddl,old_rule)=0 and strpos(ddl,new_rule)>0 then
  raise notice 'Already corrected; no change';
  return;
 end if;
 if (length(ddl)-length(replace(ddl,old_rule,'')))/length(old_rule)<>1 or strpos(ddl,new_rule)>0 then
  raise exception 'STOP: unexpected importer definition';
 end if;
 if not exists(select 1 from pg_proc where oid=target and prosecdef) then
  raise exception 'STOP: unexpected importer security mode';
 end if;
 execute replace(ddl,old_rule,new_rule);
 if strpos(pg_get_functiondef(target),new_rule)=0 or strpos(pg_get_functiondef(target),old_rule)>0 then
  raise exception 'STOP: postcondition failed';
 end if;
end $patch$;
commit;
