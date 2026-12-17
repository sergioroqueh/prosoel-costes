import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
const root=new URL("../",import.meta.url);
const read=p=>readFileSync(new URL(p,root),"utf8");

const worker=read("supabase/functions/drive-hourly-sync/index.ts");
const preview=read("supabase/functions/drive-sync-preview/index.ts");
const ui=read("app/static/tracking.js");
const parser=read("supabase/functions/drive-hourly-sync/parser.ts");
function load(rows){
  const node=(row,columns)=>({"@_r":String(row),c:Object.entries(columns).map(([col,v])=>({"@_r":col+row,"@_t":"inlineStr",is:{t:String(v)}}))});
  const xml={
    workbook:{workbook:{sheets:{sheet:{"@_name":"PEDIDOS"}}}},
    sheet:{worksheet:{sheetData:{row:[node(2,{M:"FINALIZADO",H:"CONCEPTO",F:"UDS."}),...rows.map(([n,c])=>node(n,c))]}}},
    styles:{styleSheet:{fills:{fill:[]},cellXfs:{xf:[]}}}
  };
  return runInNewContext(parser.split("\n").filter(l=>!l.startsWith("import ")).join("\n").replace(/^export /gm,"")+"\n({readPedidosXlsx,compareSource})",{
    XMLParser:class{parse(key){return xml[key]}},unzipSync:()=>({"xl/workbook.xml":"workbook","xl/worksheets/sheet1.xml":"sheet","xl/styles.xml":"styles"}),strFromU8:x=>x
  });
}
const order=(id,date,requested="2026-12-15")=>({A:id,B:date,I:requested,F:1,G:"TEST",H:"Material sintético",C:"PROVEEDOR",D:"PERSONA",E:"OBRA"});
const rows=[[3,order("26/001","2026-12-14")],[4,order("26/002","15/12/0226")],[5,{F:2,G:"OTHER",H:"Continuación"}],[6,order("26/003","2026-12-16")]];
test("same reader implementation in both functions",()=>assert.equal(parser,read("supabase/functions/drive-sync-preview/parser.ts")));
test("strict remains default and quarantine isolates entire order",()=>{
  const api=load(rows);
  assert.throws(()=>api.readPedidosXlsx(new ArrayBuffer(1)),/xlsx_missing_order_date_4/);
  const x=api.readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true});
  assert.equal(x.orders.map(o=>o.order_reference).join(","),"26/001,26/003");
  assert.equal(x.orders[0].lines.length,1);assert.equal(x.orders[1].lines.length,1);
  assert.equal(x.summary.quarantined_orders,1);assert.equal(x.summary.quarantined_lines,2);
  assert.equal(x.validation_details[0].cell,"B4");assert.equal(x.validation_details[0].current,"15/12/0226");
  assert.equal(x.validation_details[0].suggested_value,"2026-12-15");
  const diff=api.compareSource(x.orders,[{id:2,source_row:4,order_reference:"26/002"}],[],{quarantined_references:x.quarantined_references});
  assert.equal(diff.counts.removed_orders,0);assert.equal(diff.requires_review,true);
});
test("all invalid: empty accepted list; no suggestion from mismatched year",()=>{
  const x=load([[3,order("26/001","","2025-12-15")]]).readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true});
  assert.equal(x.orders.length,0);assert.equal(x.validation_details[0].suggested_value,null);
  assert.equal(x.validation_details[0].code,"missing_order_date");
});
test("invalid calendar ISO blocked; impossible year blocked",()=>{
  const x=load([[3,order("26/001","2026-02-30")],[4,order("26/002","0226-12-15")]]).readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true});
  assert.equal(x.orders.length,0);assert.equal(x.summary.quarantined_orders,2);
});
test("duplicates and ambiguous quantities stay fatal even inside quarantine",()=>{
  const dup=load([[3,order("26/001","2026-12-15")],[4,order("26/001","bad")]]);
  assert.throws(()=>dup.readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true}),/duplicate_order_reference/);
  const qty=load([[3,{...order("26/001","bad"),F:"2 cajas (24)"}]]);
  assert.throws(()=>qty.readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true}),/invalid_quantity/);
});
test("fixed workbook restores strict import",()=>{
 const fixed=load(rows.map(([n,c])=>[n,n===4?{...c,B:"2026-12-15"}:c]));
 const x=fixed.readPedidosXlsx(new ArrayBuffer(1),{isolateInvalidDates:true});
 assert.equal(x.orders.length,3);assert.equal(x.summary.quarantined_orders,0);
});
test("partial guard precedes atomic snapshot and preview read-only",()=>{
 assert.ok(worker.indexOf('if(snapshot.summary.quarantined_orders>0)return await partialReceipts')<worker.indexOf('db.rpc("tracking_apply_pilot_snapshot"'));
 assert.match(worker,/snapshot.orders.length\?await db.rpc\("tracking_apply_verified_receipts"/);
 assert.doesNotMatch(preview,/\.insert\(|\.upsert\(|\.update\(|\.delete\(/);
 assert.match(ui,/escapeHtml\(line\)/);assert.match(ui,/rel="noopener noreferrer"/);
});
