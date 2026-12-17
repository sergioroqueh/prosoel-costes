import { createClient } from "npm:@supabase/supabase-js@2";
import { readPedidosXlsx, compareSource } from "./parser.ts";
import { readLegacyRecentXlsx } from "./legacy.ts";

// Backend-only hourly worker. The entrypoint is public at network level but ALWAYS
// validates the cryptographically random cron credential held in Supabase Vault.
// No code path accepts a browser/user token or modifies the original Google file.
const allowedOrigin = "https://sergioroqueh.github.io";
const cors = {
  "Access-Control-Allow-Origin": allowedOrigin,
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
  "Vary": "Origin",
};
function reply(status, state, message, extra = {}) {
  return new Response(JSON.stringify({ state, message, ...extra }), { status, headers: cors });
}
function encodeBase64Url(bytes) {
  let binary = "";
  for (const item of bytes) binary += String.fromCharCode(item);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
function utf8(value) { return new TextEncoder().encode(value); }
async function getGoogleToken(account) {
  if (!account || account.type !== "service_account" ||
      !String(account.client_email || "").endsWith(".gserviceaccount.com") ||
      typeof account.private_key !== "string" ||
      account.token_uri !== "https://oauth2.googleapis.com/token") {
    throw new Error("invalid_service_account_configuration");
  }
  const pem = account.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8",
    Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const input = encodeBase64Url(utf8(JSON.stringify({ alg: "RS256", typ: "JWT" }))) + "." +
    encodeBase64Url(utf8(JSON.stringify({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/drive.readonly",
      aud: account.token_uri,
      iat: now - 30,
      exp: now + 3000,
    })));
  const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, utf8(input)));
  const assertion = input + "." + encodeBase64Url(signature);
  const body = new URLSearchParams({
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion,
  });
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body,
    signal: AbortSignal.timeout(12000),
  });
  if (!response.ok) throw new Error("google_token_rejected_" + response.status);
  const result = await response.json();
  if (!result.access_token || result.token_type?.toLowerCase() !== "bearer")
    throw new Error("google_token_invalid");
  return result.access_token;
}


async function readPaged(build,limit=20000) {
 const acc=[];
 for(let offset=0;offset<limit;offset+=750){
   const {data,error}=await build(offset,offset+749);
   if(error)throw new Error("database_read_failed");
   const part=data||[];
   acc.push(...part);
   if(part.length<750)return acc;
 }
 throw new Error("oversized_source");
}
async function runOnce(db,slot=0,forceCheck=false,preferredSourceId=null) {
 const config=await db.from("tracking_sync_settings")
   .select("requested_interval_minutes,automatic_sync_enabled,auth_setup").eq("id",1).single();
 if(config.error)throw new Error("sync_settings_unreadable");
 if(!config.data.automatic_sync_enabled||config.data.auth_setup!=="validated")
   return {state:"disabled",message:"La sincronización automática no está habilitada."};
 const catalog=await db.from("tracking_drive_catalog")
   .select("file_id,source_title,status,automatic_import_enabled,last_imported_modified_at,last_imported_md5,priority_from,historical_review_policy")
   .eq("status","approved").eq("automatic_import_enabled",true).order("file_id").limit(100);
 if(catalog.error)throw new Error("catalog_unreadable");
 if((catalog.data||[]).length<1)return {state:"disabled",message:"No hay fuentes aprobadas para sincronizar."};
 if((catalog.data||[]).length>60)throw new Error("too_many_sources_per_rotation");
 const source=preferredSourceId
   ? catalog.data.find(x=>x.file_id===preferredSourceId)
   : catalog.data[slot%catalog.data.length];
 if(!source)throw new Error("requested_source_not_authorized");
 const baseline=await db.from("tracking_sources").select("id").eq("id",source.file_id).maybeSingle();
 if(baseline.error||!baseline.data)throw new Error("source_not_previously_imported");
 const log=await db.from("tracking_sync_runs").insert({
   state:"running",source_id:source.file_id,scanned_files:1,
   message:"Comprobando cambios de la fuente piloto desde Google Drive"
 }).select("id").single();
 if(log.error||!log.data?.id)throw new Error("cannot_open_sync_log");
 const runId=log.data.id;
 async function complete(state,message,summary={},counters={}) {
   const updates={state,message,finished_at:new Date().toISOString(),
      change_summary:{...summary,counts:counters},
      updated_files:((state==="success"&&Object.values(counters).some(v=>Number(v)>0))||
        (state==="partial"&&Number(counters.safe_receipts_applied)>0))?1:0,
      unchanged_files:state==="skipped"||state==="success"&&Object.values(counters).every(v=>Number(v)===0)?1:0,
      rejected_files:state==="partial"||state==="error"?1:0};
   await db.from("tracking_sync_runs").update(updates).eq("id",runId);
   if(state==="partial"||state==="error")await db.from("tracking_drive_catalog")
       .update({import_error:message}).eq("file_id",source.file_id);
 }
 try{
   const secret=Deno.env.get("PROSOEL_GOOGLE_SERVICE_ACCOUNT_JSON");
   if(!secret)throw new Error("google_service_credential_missing");
   let token;
   try{token=await getGoogleToken(JSON.parse(secret));}
   catch{throw new Error("google_token_failed");}
   const url="https://www.googleapis.com/drive/v3/files/"+encodeURIComponent(source.file_id);
   const headers={Authorization:"Bearer "+token};
   const metaResp=await fetch(url+"?fields=id,name,mimeType,modifiedTime,size,md5Checksum,capabilities(canDownload)",
     {headers,signal:AbortSignal.timeout(16000)});
   if(!metaResp.ok)throw new Error("google_metadata_rejected_"+metaResp.status);
   const meta=await metaResp.json();
   if(meta.id!==source.file_id || meta.mimeType!=="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      || meta.capabilities?.canDownload===false)throw new Error("drive_source_not_downloadable");
   if(!meta.modifiedTime||Number(meta.size)>12000000)throw new Error("file_metadata_invalid");
   const prior=source.last_imported_modified_at && new Date(source.last_imported_modified_at).getTime()===new Date(meta.modifiedTime).getTime();
   const md5Matches=!meta.md5Checksum || !source.last_imported_md5 ||
      meta.md5Checksum.toLowerCase()===source.last_imported_md5.toLowerCase();
   if(prior&&md5Matches&&!forceCheck){
     await complete("skipped","Sin cambios en Google Drive.");
     return {state:"unchanged",source:source.source_title};
   }
   const result=await fetch(url+"?alt=media",{headers,signal:AbortSignal.timeout(25000)});
   if(!result.ok)throw new Error("google_download_rejected_"+result.status);
   const bytes=await result.arrayBuffer();
   if(bytes.byteLength>12000000)throw new Error("xlsx_too_large");
   let snapshot;
   const legacy=source.priority_from==="2026-07-01"&&source.historical_review_policy==="defer_before_priority";
   if(legacy){
     let parsed;
     try{parsed=readLegacyRecentXlsx(bytes,"2026-07-01");}
     catch(e){throw new Error("legacy_parser_"+String(e?.message||"unknown").slice(0,90));}
     if(!parsed.compatible || parsed.orders.length===0)throw new Error("legacy_template_requires_review");
     const stored=await db.from("tracking_legacy_review")
       .select("source_row,source_sheet,order_reference,order_date,reason,issues_json,review_status")
       .eq("source_id",source.file_id).eq("review_status","pending").order("source_row").limit(500);
     if(stored.error)throw new Error("cannot_verify_legacy_quarantine");
     const oldReview=stored.data||[];
     const encodeIssue=x=>[x.source_row,x.reason,x.qty_raw||"",x.reference||""].join("|");
     const reviewKey=x=>[
       x.source_row,x.source_sheet,x.order_reference||"",x.order_date||"",
       x.reason, (x.issues||x.issues_json||[]).map(encodeIssue).sort().join(";")
     ].join("::");
     const oldKeys=oldReview.map(reviewKey).sort();
     const newKeys=parsed.review.map(reviewKey).sort();
     if(oldReview.some(x=>x.review_status!=="pending")||
       oldKeys.length!==newKeys.length||
       oldKeys.some((x,i)=>x!==newKeys[i])){
       await complete("partial","La revisión histórica cambió: necesita comprobarse sin generar reclamaciones.",
         parsed.summary,{quarantine_changed:1});
       return {state:"needs_review",source:source.source_title,reason:"quarantine_changed"};
     }
     snapshot={orders:parsed.orders,summary:{
       orders:parsed.summary.accepted_orders,lines:parsed.summary.lines,
       received:parsed.summary.received,completed:parsed.summary.completed,
       partial:parsed.summary.partial,noneReceived:parsed.summary.noneReceived,
       review_records:parsed.summary.review_records
     }};
   } else {
     try{snapshot=readPedidosXlsx(bytes,{isolateInvalidDates:true});}
     catch(e){throw new Error("xlsx_validation_"+String(e?.message||"unknown").slice(0,100));}
   }
   const known=await readPaged((low,high)=>db.from("tracking_orders")
      .select("id,source_row,order_reference,order_date,drive_finalized,supplier,responsible,delivery_location")
      .eq("source_id",source.file_id).order("id").range(low,high));
   if(known.length===0)throw new Error("missing_baseline");
   const existingLines=[];
   for(let i=0;i<known.length;i+=120){
     const ids=known.slice(i,i+120).map(o=>o.id);
     existingLines.push(...await readPaged((low,high)=>db.from("tracking_lines")
       .select("order_id,source_row,reference,description,requested_qty,observations,albaran,drive_line_finalized")
       .in("order_id",ids).order("id").range(low,high)));
   }
   const diff=compareSource(snapshot.orders,known,existingLines,{priority_from:source.priority_from,quarantined_references:snapshot.quarantined_references});
   // Los cambios estructurales NO deben bloquear las recepciones verificadas.
   // La RPC comprueba de nuevo en base de datos identidad de pedido y línea
   // (fila, referencia, descripción y cantidad), y sólo acepta verde + SI.
   // Mantiene el conflicto abierto y NO avanza la versión importada del libro.
   async function partialReceipts(reason) {
     const partial=snapshot.orders.length?await db.rpc("tracking_apply_verified_receipts",{
       p_source_id:source.file_id,p_orders:snapshot.orders,p_run_id:runId
     }):{data:{},error:null};
     if(partial.error)throw new Error("partial_apply_rejected_"+
       String(partial.error.message||"database").slice(0,120));
     const result=partial.data||{};
     const applied=Number(result.safe_receipts_applied)||0;
     const quarantined=Number(snapshot.summary.quarantined_orders)||0;
     const message=(quarantined?quarantined+" pedido(s) aislados por fecha inválida o ausente. ":"Revisión estructural pendiente: ")+applied+
       " recepciones seguras aplicadas; verificar las demás diferencias.";
     await complete("partial",message,
       {...snapshot.summary,partial_reason:reason,partial_applied:applied,validation_details:snapshot.validation_details||[],review_details:diff.review_details,review_total:diff.review_total,date_details:diff.date_details},
       {...diff.counts,safe_receipts_applied:applied,
         unsafe_matches:Number(result.unmatched_or_conflicting)||0});
     return {state:"needs_review",source:source.source_title,
       safe_receipts_applied:applied,diff:diff.counts};
   }
   if(snapshot.summary.quarantined_orders>0)return await partialReceipts("order_date_quarantine");
   if(diff.requires_review) {
     return await partialReceipts("snapshot_structural_difference");
   }
   const saved=await db.rpc("tracking_apply_pilot_snapshot",{
     p_source_id:source.file_id,p_orders:snapshot.orders,p_modified_at:meta.modifiedTime,
     p_md5:meta.md5Checksum||"unavailable",p_run_id:runId
   });
   if(saved.error) {
     // El comparador de JS no ve todos los campos estructurales de la RPC.
     // Evita que un único rechazo estructural bloquee recepciones seguras.
     const code=String(saved.error.message||"");
     const structural=new Set([
       "existing_order_structure_changed","existing_line_identity_changed",
       "existing_order_lines_missing","existing_order_line_missing",
       "source_order_removed_or_renamed","non_appended_new_order",
       "received_line_reopened_requires_review","order_completion_not_equal_to_lines"
     ]);
     if(structural.has(code))return await partialReceipts(code);
     throw new Error("apply_rejected_"+code.slice(0,120));
   }
   const updated=saved.data||{};
   await complete("success","Fuente comprobada y actualización atómica confirmada.",
     {...snapshot.summary,date_details:diff.date_details},updated);
   return {state:"success",source:source.source_title,changes:updated};
 }catch(e) {
   const message=String(e?.message||"synchronization_failed").slice(0,190);
   console.error("PROSOEL sync:",message);
   await complete("error","Error de sincronización: "+message);
   return {state:"error",message:"El Excel se ha conservado sin modificar la base; revisa el historial.",detail:message};
 }
}
Deno.serve(async (request)=>{
 if(request.method!=="POST")return reply(405,"method_not_allowed","Solo POST.");
 const key=request.headers.get("x-prosoel-cron-secret")||"";
 if(!/^[a-fA-F0-9]{64}$/.test(key))return reply(401,"unauthorized","No autorizado.");
 const url=Deno.env.get("SUPABASE_URL");
 const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!service)return reply(503,"server_config","Falta configuración del backend.");
 const db=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
 const auth=await db.rpc("tracking_verify_cron_token",{p_token:key});
 if(auth.error||auth.data!==true)return reply(403,"forbidden","No autorizado.");
 try {
   let payload={};try{payload=await request.json();}catch{}
   const slot=payload.slot??0;
   if(!Number.isInteger(slot)||slot<0||slot>10000)
     return reply(400,"bad_slot","Índice de sincronización inválido.");
   const manual=payload.manual_queue===true;
   let claimedId=null;
   if(manual) {
     const claim=await db.rpc("tracking_claim_manual_refresh");
     if(claim.error)throw new Error("manual_queue_claim_failed");
     claimedId=claim.data||null;
     if(!claimedId)return reply(200,"idle","No hay solicitudes manuales pendientes.");
   }
   let response;
   try{
     response=await runOnce(db,slot,manual||payload.force_check===true,claimedId);
   }catch(e){
     if(manual&&claimedId) await db.from("tracking_manual_refresh_queue")
       .update({status:"error",processed_at:new Date().toISOString(),message:"La ejecución necesita revisión"})
       .eq("source_id",claimedId).eq("status","running");
     throw e;
   }
   if(manual&&claimedId){
     const succeeded=response.state==="success"||response.state==="unchanged";
     const update=await db.from("tracking_manual_refresh_queue")
       .update({
         status:succeeded?"done":"error",
         processed_at:new Date().toISOString(),
         message:succeeded?"Drive comprobado correctamente":"Revisión necesaria: "+String(response.state||"error").slice(0,80)
       }).eq("source_id",claimedId).eq("status","running");
     if(update.error)throw new Error("manual_queue_finish_failed");
   }
   return reply(200,response.state,"Comprobación ejecutada.",response);
 }catch(e){
   console.error("PROSOEL cron:",String(e?.message||"error").slice(0,140));
   return reply(503,"sync_problem","No se pudo procesar la comprobación.");
 }
});
