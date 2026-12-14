\set ON_ERROR_STOP on
-- Isolated synthetic PostgreSQL only. Previous schema/test is itself guarded by disposable flag.
\ir test_catalog_documentary_r06d.sql
\ir catalog_approval_r06e.sql
\ir catalog_range_r06e.sql
begin;
-- Additional independent synthetic material and offer.
insert into public.commercial_items values (3,null,null,'pending','');
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
values(4,1,3,'DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO',20,14,true,9);
insert into public.catalog_offer_facts values(2,'price','TEST','TEST BRAND','0002','ud',current_date-1,current_date+30,'O2',repeat('9',64),repeat('8',64),16,0.4,'{"description":"DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO"}');
insert into public.catalog_offer_sources values(1,2,'Histórico',9,'[]');
select set_config('test.full_evidence',jsonb_build_object('manufacturer','TEST BRAND','manufacturerReference','0001','subcategory','downlight','unit','ud','scope','supply_only','restriction','unrestricted','priceBasis','net_ex_vat_ex_raee',
 'attributes','{"power_w":5,"lumens":450,"cct_k":4000,"ip":"IP44","mounting":"EMPOTRADO"}'::jsonb,
 'attributeEvidence',(select jsonb_object_agg(key,jsonb_build_object('value',value,'document','synthetic.pdf','locator','p1')) from jsonb_each('{"power_w":5,"lumens":450,"cct_k":4000,"ip":"IP44","mounting":"EMPOTRADO"}'::jsonb)),
 'identityEvidence','{"document":"synthetic.pdf","locator":"p1"}'::jsonb,'commercialEvidence','{"document":"synthetic.xlsx","locator":"row 1"}'::jsonb,
 'quantityRule','{"kind":"range","min":1,"max":20,"evidence":"synthetic row 1"}'::jsonb,
 'confirmations','{"technical":true,"unit":true,"commercial":true,"comparability":true}'::jsonb)::text,true);
select set_config('test.range_query',jsonb_build_object('brand','TEST BRAND','unit','ud','quantity',10,'asOf',(statement_timestamp() at time zone 'Europe/Madrid')::date,'ageDays',365,'attributes','{"power_w":5,"lumens":450,"cct_k":4000,"ip":"IP44","mounting":"EMPOTRADO"}'::jsonb)::text,true);
do $$ begin
 if (select approvals_enabled or ranges_enabled from private.catalog_release_gate_v1) then raise exception 'FAIL release defaults';end if;
 if has_table_privilege('authenticated','private.catalog_release_gate_v1','update') or has_table_privilege('authenticated','private.catalog_approval_events_v1','insert') or has_table_privilege('authenticated','private.catalog_approval_events_v1','select') then raise exception 'FAIL direct access';end if;
 if has_function_privilege('anon','public.catalog_range_preview_v1(text,jsonb)','execute') or has_function_privilege('anon','public.catalog_approval_get_v1(text,text)','execute') then raise exception 'FAIL anon grants';end if;
 if private.catalog_numeric_stats_v1(array[1,2,7,10]::numeric[])->'median'<>'4.5'::jsonb then raise exception 'FAIL even median';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.catalog_range_preview_v1('downlight','{}');raise exception 'FAIL outsider';exception when insufficient_privilege then null;end;
 begin perform private.catalog_approval_get_v1('purchase','1');raise exception 'FAIL private outsider';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare r jsonb;o jsonb;begin
 r:=public.catalog_range_preview_v1('downlight',current_setting('test.range_query')::jsonb);
 if r->>'status'<>'hold_disabled' or r->'purchase'<>'null'::jsonb or r->'offer'<>'null'::jsonb or r->>'estimate_ready'<>'false' then raise exception 'FAIL gate disabled';end if;
 o:=public.catalog_approval_get_v1('purchase','1');
 if o->>'state'<>'pending' or o->>'approval_writes_enabled'<>'false' then raise exception 'FAIL initial approval state';end if;
 begin perform public.catalog_approval_append_v1('purchase','1',o->>'fact_revision',o->>'identity_revision',1,0,'approved','synthetic','p1','test');raise exception 'FAIL disabled approval';exception when object_not_in_prerequisite_state then null;end;
end $$;
reset role;
-- Test-only enablement by isolated DB owner, never a production migration instruction.
update private.catalog_release_gate_v1 set approvals_enabled=true;
set local role authenticated;
do $$
declare src text;oid text;r jsonb;o jsonb;e jsonb:=current_setting('test.full_evidence')::jsonb;review_id bigint;approval_id bigint;ref text;
begin
 for src,oid,ref in select * from (values('purchase','1','0001'),('purchase','4','0002'),('offer','1','0001'),('offer','2','0002')) t loop
  o:=public.catalog_review_get_v1(src,oid)->'observation';
  r:=public.catalog_review_append_v1(src,oid,o->>'fact_revision',o->>'identity_revision',0,'reviewed',jsonb_set(e,'{manufacturerReference}',to_jsonb(ref)));
  review_id:=(r->>'event_id')::bigint;
  if public.catalog_approval_get_v1(src,oid)->>'state'<>'pending' then raise exception 'FAIL reviewed implicitly approved';end if;
  begin perform public.catalog_approval_append_v1(src,oid,repeat('0',64),o->>'identity_revision',review_id,0,'approved','synthetic','p1','test');raise exception 'FAIL stale fact';exception when serialization_failure then null;end;
  r:=public.catalog_approval_append_v1(src,oid,o->>'fact_revision',o->>'identity_revision',review_id,0,'approved','synthetic audit','p1','documentary check');
  approval_id:=(r->>'approval_id')::bigint;
  if r->>'estimate_ready'<>'false' or public.catalog_approval_get_v1(src,oid)->>'state'<>'approved' then raise exception 'FAIL approval state';end if;
  begin perform public.catalog_approval_append_v1(src,oid,o->>'fact_revision',o->>'identity_revision',review_id,0,'approved','synthetic','p1','test');raise exception 'FAIL approval CAS';exception when serialization_failure then null;end;
 end loop;
 if public.catalog_range_preview_v1('downlight',current_setting('test.range_query')::jsonb)->>'status'<>'hold_disabled' then raise exception 'FAIL approval enables range';end if;
end $$;
reset role;
update private.catalog_release_gate_v1 set ranges_enabled=true;
set local role authenticated;
do $$
declare q jsonb:=current_setting('test.range_query')::jsonb;r jsonb; p jsonb; f jsonb;
begin
 r:=public.catalog_range_preview_v1('downlight',q);p:=r->'purchase';f:=r->'offer';
 if r->>'status'<>'preview_only' or r->>'estimate_ready'<>'false' then raise exception 'FAIL preview gate';end if;
 if p->>'sample'<>'2' or p->'net'->'min'<>'10'::jsonb or p->'net'->'median'<>'12'::jsonb or p->'net'->'max'<>'14'::jsonb or p->>'raee_unknown'<>'2' or p->'net_plus_raee'<>'null'::jsonb then raise exception 'FAIL purchase range %',p;end if;
 if f->>'sample'<>'2' or f->'net'->'median'<>'13'::jsonb or f->'raee'->'median'<>'0.3'::jsonb or f->'net_plus_raee'->'median'<>'13.3'::jsonb or f->>'raee_unknown'<>'0' then raise exception 'FAIL offer range %',f;end if;
 if f->'by_brand'->0->>'sample'<>'2' or jsonb_array_length(f->'trace')<>2 or f->>'trace_truncated'<>'false' then raise exception 'FAIL brand/trace';end if;
 r:=public.catalog_range_preview_v1('downlight',jsonb_set(q,'{quantity}','21'));
 if r->>'status'<>'no_evidence' then raise exception 'FAIL quantity mismatch';end if;
 begin perform public.catalog_range_preview_v1('downlight',q #- '{attributes,lumens}');raise exception 'FAIL partial profile';exception when invalid_parameter_value then null;end;
 begin perform public.catalog_range_preview_v1('downlight',q||'{"net":999}');raise exception 'FAIL client price';exception when invalid_parameter_value then null;end;
end $$;
reset role;
-- Newest blocked sibling invalidates old purchase approval, no fallback.
insert into public.order_lines_effective(id,order_id,commercial_item_id,description_original,quantity,net_unit_price,usable_for_prices,source_row)
values(5,1,1,'BLOCKED SYNTHETIC ROW',20,1,false,10);
-- Another commercial identity with known same maker/ref blocks that offer product, even unreviewed.
insert into public.catalog_offer_facts values(3,'price','OTHER SYNTHETIC','TEST BRAND','0001','ud',current_date,current_date+30,'O3',repeat('7',64),repeat('6',64),1,0,'{"description":"DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO"}');
insert into public.catalog_offer_sources values(1,3,'Histórico',11,'[]');
set local role authenticated;
do $$ declare r jsonb;q jsonb:=current_setting('test.range_query')::jsonb;o jsonb;begin
 if public.catalog_approval_get_v1('purchase','1')->>'state'<>'stale' then raise exception 'FAIL new sibling stale';end if;
 r:=public.catalog_range_preview_v1('downlight',q);
 if r->'purchase'->>'sample'<>'1' or r->'purchase'->'net'->'min'<>'14'::jsonb then raise exception 'FAIL blocked newer fallback';end if;
 if r->'offer'->>'sample'<>'1' or r->'offer'->>'known_collision_held'<>'1' or r->'offer'->'net'->'min'<>'16'::jsonb then raise exception 'FAIL cross identity collision';end if;
 o:=public.catalog_approval_get_v1('offer','2');
 r:=public.catalog_approval_append_v1('offer','2',o->>'fact_revision',o->>'identity_revision',(o->>'review_event_id')::bigint,(o->>'latest_approval_id')::bigint,'revoked','synthetic audit','p2','revocation');
 if public.catalog_approval_get_v1('offer','2')->>'state'<>'revoked' then raise exception 'FAIL revocation';end if;
 r:=public.catalog_range_preview_v1('downlight',q);
 if r->'offer'->>'sample'<>'0' then raise exception 'FAIL revoked included';end if;
end $$;
reset role;
update private.catalog_release_gate_v1 set ranges_enabled=false,approvals_enabled=false;
set local role authenticated;
do $$ begin
 if public.catalog_range_preview_v1('downlight',current_setting('test.range_query')::jsonb)->>'status'<>'hold_disabled' then raise exception 'FAIL shutdown';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from private.catalog_approval_events_v1)<>5 then raise exception 'FAIL ledger preservation';end if;
end $$;
rollback;
\echo PASS: R06E default-off gates, approval CAS, source-separated ranges, RAEE, collision, stale and revoke

\ir catalog_disable_r06e.sql
do $$ begin
 if has_function_privilege('authenticated','public.catalog_range_preview_v1(text,jsonb)','execute')
 or has_function_privilege('authenticated','private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text)','execute') then raise exception 'FAIL disable grants';end if;
 if not has_function_privilege('authenticated','public.catalog_review_get_v1(text,text)','execute') then raise exception 'FAIL preexisting review disabled';end if;
 if (select approvals_enabled or ranges_enabled from private.catalog_release_gate_v1) then raise exception 'FAIL disable gates';end if;
end $$;
\echo PASS: R06E independent emergency shutdown
