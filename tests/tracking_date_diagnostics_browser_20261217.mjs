import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { chromium } from "playwright";
const root=new URL("../app/static/",import.meta.url);
const html=await readFile(new URL("index.html",root),"utf8");
const start=html.indexOf('<section id="trackingWorkspace"');
const end=html.indexOf("</section>",start);
assert.ok(start>=0&&end>start);
const section=html.slice(start,end+10).replace('class="tracking-workspace hidden"','class="tracking-workspace"');
const pageHtml='<!doctype html><meta charset="utf-8">'+section+'<script type="module" src="/fixture.js"></script>';
const fixture="import { initTracking } from \"/tracking.js\";\nconst id=\"syntheticWorkbook_1234\";\nconst issue={order_reference:\"26/002\",row:4,cell:\"B4\",field:\"Fecha de pedido\",current:\"<img src=x onerror=alert(1)>\",suggested_value:\"2026-12-15\",suggestion_source:\"Fecha de solicitud (I4)\",reason:\"Fecha inválida\"};\nconst tables={\ntracking_sources:[{id,display_name:\"OBRA PRUEBA\"}],\ntracking_drive_catalog:[{file_id:id,folder_id:\"folder\",source_title:\"Libro sintético.xlsx\",status:\"approved\",automatic_import_enabled:true}],\ntracking_drive_folders:[{folder_id:\"folder\",folder_label:\"OBRA PRUEBA\",classification:\"active\"}],\ntracking_sync_settings:{requested_interval_minutes:74,automatic_sync_enabled:true,auth_setup:\"validated\"},\ntracking_sync_runs:[{source_id:id,state:\"partial\",message:\"1 pedido aislado\",change_summary:{quarantined_orders:1,validation_details:[issue],review_details:[]}}],\ntracking_legacy_review:[],tracking_new_work_requests:[],tracking_manual_refresh_queue:[],tracking_orders:[],tracking_lines:[],tracking_decisions:[]\n};\nconst client={from(name){const result={data:tables[name]||[],error:null};const q={then(resolve){return Promise.resolve(result).then(resolve)}};for(const m of [\"select\",\"order\",\"limit\",\"eq\",\"maybeSingle\",\"gte\",\"lte\",\"range\",\"in\"])q[m]=()=>q;return q;},functions:{async invoke(name){if(name!==\"drive-sync-preview\")throw Error(\"unexpected call\");return {data:{source:\"OBRA PRUEBA\",summary:{orders:2,lines:2,completed:0,partial:0,received:0,quarantined_orders:1,quarantined_lines:2},diff:{counts:{new_orders:0},requires_review:true,review_details:[]},validation_details:[issue],baseline_matched:false}}}}};\nconst escapeHtml=s=>String(s??\"\").replaceAll(\"&\",\"&amp;\").replaceAll(\"<\",\"&lt;\").replaceAll(\">\",\"&gt;\").replaceAll('\"',\"&quot;\").replaceAll(\"'\",\"&#39;\");\ninitTracking({client,escapeHtml,canManageSources:()=>true}).open();";

const server=createServer(async(req,res)=>{
  try{
    const path=new URL(req.url,"http://localhost").pathname;
    if(path==="/"){res.setHeader("Content-Type","text/html; charset=utf-8");return res.end(pageHtml);}
    if(path==="/fixture.js"){res.setHeader("Content-Type","text/javascript; charset=utf-8");return res.end(fixture);}
    if(!/^\/tracking(?:_export)?\.js$/.test(path)){res.statusCode=404;return res.end();}
    res.setHeader("Content-Type","text/javascript; charset=utf-8");res.end(await readFile(new URL(path.slice(1),root),"utf8"));
  }catch{res.statusCode=500;res.end();}
});
await new Promise(r=>server.listen(0,"127.0.0.1",r));
let browser;
try{
 browser=await chromium.launch({headless:true});
 for(const viewport of [{width:1280,height:800},{width:390,height:844}]){
  const page=await browser.newPage({viewport});
  const errors=[];page.on("pageerror",e=>errors.push(String(e)));
  await page.goto("http://127.0.0.1:"+server.address().port);
  await page.locator('[data-tracking-view="sources"]').click();
  const issue=page.locator(".tracking-source-issues");
  await issue.waitFor();
  assert.match(await issue.innerText(),/Celda B4/);
  assert.match(await issue.innerText(),/2026-12-15/);
  assert.match(await issue.innerText(),/<img src=x onerror=alert\(1\)>/);
  assert.equal(await issue.locator("img").count(),0);
  assert.equal(await issue.getByRole("link",{name:"Abrir Excel original"}).getAttribute("href"),"https://drive.google.com/open?id=syntheticWorkbook_1234");
  await page.locator("#trackingProject").selectOption("syntheticWorkbook_1234");
  await page.locator("#trackingPreviewGoogle").click();
  await page.locator("#trackingGoogleResult a").waitFor();
  const result=await page.locator("#trackingGoogleResult").innerText();
  assert.match(result,/1 pedido\(s\) aislados/);
  assert.match(result,/No se ha aplicado ningún cambio/);
  assert.match(result,/Celda B4/);
  assert.equal(await page.locator("#trackingGoogleResult img").count(),0);
  assert.deepEqual(errors,[]);
  console.log("PASS navegador "+viewport.width+"px: diagnóstico, enlace, escape HTML, preview de lectura.");
  await page.close();
 }
}finally{await browser?.close();server.close();}
