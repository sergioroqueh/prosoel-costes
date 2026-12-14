// R06B: fail-closed RPC client. Session gate is visual only; all authorization is enforced by server RPCs.
import {buildReviewEvidence,buildAdvancedQuery} from "./catalog_documentary_review.mjs";
import {fieldsFor} from "./catalog_price_estimator.mjs";
export function createCatalogClient({client,canOpen}){
 let epoch=0,active=false;
 const obj=x=>x!==null&&typeof x==="object"&&!Array.isArray(x);
 const source=x=>x==="compra"||x==="oferta";
 const observationSource=x=>x==="purchase"||x==="offer";
 const id=x=>typeof x==="string"&&/^[1-9][0-9]{0,18}$/.test(x);
 const hash=x=>typeof x==="string"&&/^[a-f0-9]{64}$/.test(x);
 const candidateId=(s,x)=>s==="compra"?id(x):s==="oferta"&&hash(x);
 const value=x=>typeof x==="number"&&Number.isFinite(x)||typeof x==="string"&&x.length>0&&x.length<=100;
 const sub=x=>typeof x==="string"&&/^[a-z_]{1,60}$/.test(x);
 const text=x=>typeof x==="string"&&x.length>0;
 const err=(code,message)=>Object.assign(new Error(message),{code});
 function close(){active=false;epoch++;}
 function open(){close();if(!canOpen())return false;active=true;return true;}
 function invalidate(){epoch++;}
 async function call(name,args){
  if(!active||!canOpen())throw err("denied","Acceso al catálogo no autorizado.");
  const token=epoch;
  let response;
  try{response=await client.rpc(name,args);}catch{if(token!==epoch||!active||!canOpen())throw err("stale","Consulta descartada.");throw err("network","No se pudo contactar con el catálogo.");}
  if(token!==epoch||!active||!canOpen())throw err("stale","Consulta descartada.");
  if(response?.error){
   const code=response.error.code;
   if(code==="42501"||code==="PGRST301"){close();throw err("denied","Acceso al catálogo no autorizado.");}
   if(code==="55000")throw err("hold","Aprobaciones desactivadas por el servidor.");
   if(code==="40001")throw err("conflict","La evidencia ha cambiado. Recarga la ficha antes de guardar.");
   if(code==="PGRST202"||code==="42883")throw err("not_installed","El catálogo privado todavía no está habilitado.");
   throw err("rpc","No se pudo completar la operación. No se ha confirmado ningún cambio.");
  }
  const d=response?.data;
  if(!obj(d)||d.estimate_ready!==false)throw err("contract","Respuesta no válida. Estimación bloqueada.");
  return d;
 }
 function checkPage(d,valid,limit){
  if(!Array.isArray(d.items)||d.items.length>limit||d.items.some(x=>!valid(x)))throw err("contract","Respuesta de página no válida.");
  return d;
 }
 async function options(category,s=null){
  if(!sub(category)||s!==null&&!source(s))throw err("input","Filtro inválido.");
  const d=await call("catalog_navigation_options_v1",{p_subcategory:category,p_source:s});
  if(typeof d.truncated!=="boolean")throw err("contract","Opciones no válidas.");
  checkPage(d,x=>obj(x)&&value(x.browse_value)&&Number.isSafeInteger(x.candidate_count)&&x.candidate_count>0,500);
  return {items:d.items.map(x=>({value:x.browse_value,count:x.candidate_count})),truncated:d.truncated};
 }
 async function candidates({subcategory,s=null,browse=null,cursor=null,reviewQuery=null}){
  if(!sub(subcategory)||s!==null&&!source(s)||browse!==null&&!value(browse)||cursor!==null&&(!obj(cursor)||!candidateId(cursor.source,cursor.id)))throw err("input","Filtro inválido.");
  const args={p_source:s,p_subcategory:subcategory,p_browse:browse,p_after_source:cursor?.source??null,p_after_id:cursor?.id??null,p_limit:30};
  let d;
  if(reviewQuery!==null){
   const q=buildAdvancedQuery(subcategory,reviewQuery);
   d=await call("catalog_review_search_v1",{...args,p_query:q});
   if(d.reviewed_only!==true)throw err("contract","Respuesta de revisión no válida.");
  }else d=await call("catalog_candidates_page_v1",args);
  checkPage(d,x=>obj(x)&&candidateId(x.source,x.id)&&x.subcategory===subcategory&&(s===null||x.source===s)&&(browse===null||x.browse_value===browse)&&value(x.browse_value)&&x.estimate_ready===false&&["incompleto","perfil_minimo_completo"].includes(x.profile_state),30);
  const items=d.items.map(x=>({source:x.source,id:x.id,subcategory:x.subcategory,parameter:x.browse_value,state:x.profile_state}));
  if(new Set(items.map(x=>JSON.stringify([x.source,x.id]))).size!==items.length)throw err("contract","Candidatos duplicados.");
  const next=d.next_cursor;
  if(next!==null&&(!obj(next)||!candidateId(next.source,next.id)||!items.length||next.source!==items.at(-1).source||next.id!==items.at(-1).id))throw err("contract","Cursor inválido.");
  return {items,next};
 }
 async function observations(candidate,cursor=null){
  if(!obj(candidate)||!candidateId(candidate.source,candidate.id)||cursor!==null&&!id(cursor))throw err("input","Candidato inválido.");
  const d=await call("catalog_candidate_observations_v1",{p_source:candidate.source,p_id:candidate.id,p_after:cursor,p_limit:30});
  const expected=candidate.source==="compra"?"purchase":"offer";
  checkPage(d,x=>obj(x)&&x.source===expected&&id(x.observation_id)&&typeof x.source_eligible==="boolean"&&(x.observation_date===null||text(x.observation_date)),30);
  const items=d.items.map(x=>({source:x.source,id:x.observation_id,date:x.observation_date,eligible:x.source_eligible}));
  if(new Set(items.map(x=>x.id)).size!==items.length||d.next_cursor!==null&&(!id(d.next_cursor)||d.next_cursor!==items.at(-1)?.id))throw err("contract","Localizadores inválidos.");
  return {items,next:d.next_cursor};
 }
 async function detail(locator){
  if(!obj(locator)||!observationSource(locator.source)||!id(locator.id))throw err("input","Observación inválida.");
  const d=await call("catalog_review_get_v1",{p_source:locator.source,p_observation_id:locator.id});
  const o=d.observation;
  if(!obj(o)||o.source!==locator.source||o.observation_id!==locator.id||!hash(o.fact_revision)||!hash(o.identity_revision)||!obj(o.fact)||typeof o.source_eligible!=="boolean"||!(d.latest_event_id==="0"||id(d.latest_event_id))||!["pending","stale","draft","reviewed","rejected","conflict"].includes(d.state)||!Array.isArray(d.history)||d.history.length>100)throw err("contract","Ficha no válida.");
  // Keep the detail scoped to one observation. Never certify a complete estimation snapshot.
  return {observation:o,state:d.state,eventId:d.latest_event_id,history:d.history,latestEvent:d.latestEvent??null,estimateReady:false};
 }
 async function saveDraft(detail,notes,decision="draft"){
  if(!["draft","rejected","conflict"].includes(decision)||typeof notes!=="string"||notes.trim().length===0||notes.length>4000)throw err("input","Indica el motivo o las notas de revisión.");
  const o=detail?.observation;
  if(!obj(o)||!observationSource(o.source)||!id(o.observation_id)||!hash(o.fact_revision)||!hash(o.identity_revision)||!(detail.eventId==="0"||id(detail.eventId)))throw err("input","Recarga la ficha antes de guardar.");
  // Preserve existing documented evidence. Do not copy source prices or unknown keys.
  const allowed=["manufacturer","manufacturerReference","subcategory","attributes","attributeEvidence","unit","quantityRule","scope","restriction","priceBasis","confirmations","identityEvidence","commercialEvidence"];
  const prev=detail.state==="stale"?null:detail.latestEvent?.evidence;
  const evidence=Object.fromEntries(allowed.filter(k=>obj(prev)&&Object.hasOwn(prev,k)).map(k=>[k,prev[k]]));
  evidence.notes=notes.trim();
  const d=await call("catalog_review_append_v1",{p_source:o.source,p_observation_id:o.observation_id,p_fact_revision:o.fact_revision,p_identity_revision:o.identity_revision,p_expected_event:detail.eventId,p_decision:decision,p_evidence:evidence});
  if(!id(d.event_id)||d.decision!==decision)throw err("contract","No se ha podido confirmar la revisión.");
  return {eventId:d.event_id,decision:d.decision,estimateReady:false};
 }
 async function saveEvidence(detail,input,decision="draft"){
  const o=detail?.observation;
  if(!obj(o)||!observationSource(o.source)||!id(o.observation_id)||!hash(o.fact_revision)||!hash(o.identity_revision)||!(detail.eventId==="0"||id(detail.eventId)))throw err("input","Recarga la ficha antes de guardar.");
  const built=buildReviewEvidence(input,{decision,observation:o});
  if(!built.ok)throw err("input",built.issues.join(" · "));
  const d=await call("catalog_review_append_v1",{p_source:o.source,p_observation_id:o.observation_id,p_fact_revision:o.fact_revision,p_identity_revision:o.identity_revision,p_expected_event:detail.eventId,p_decision:decision,p_evidence:built.evidence});
  if(!id(d.event_id)||d.decision!==decision)throw err("contract","No se ha podido confirmar la revisión.");
  return {eventId:d.event_id,decision:d.decision,estimateReady:false};
 }
 const eventId=x=>x==="0"||id(x);
 const bounded=(x,n)=>typeof x==="string"&&x.trim().length>0&&x.trim().length<=n;
 async function approvalStatus(detail){
  const o=detail?.observation;
  if(!obj(o)||!observationSource(o.source)||!id(o.observation_id)||!hash(o.fact_revision)||!hash(o.identity_revision)||!eventId(detail.eventId))throw err("input","Recarga la ficha antes de consultar la aprobación.");
  const d=await call("catalog_approval_get_v1",{p_source:o.source,p_id:o.observation_id});
  if(!["pending","stale","approved","revoked"].includes(d.state)||!eventId(d.latest_approval_id)||!eventId(d.review_event_id)||!hash(d.fact_revision)||!hash(d.identity_revision)||typeof d.approval_writes_enabled!=="boolean"||typeof d.ranges_enabled!=="boolean"||d.ranges_enabled&&!d.approval_writes_enabled||!(d.last_decision===null||obj(d.last_decision)&&["approved","revoked"].includes(d.last_decision.decision)))throw err("contract","Estado de aprobación no válido.");
  if(d.fact_revision!==o.fact_revision||d.identity_revision!==o.identity_revision||d.review_event_id!==detail.eventId)throw err("conflict","La ficha ha cambiado. Recarga antes de decidir.");
  return d;
 }
 async function appendApproval(detail,state,input){
  const o=detail?.observation;
  if(!obj(o)||!observationSource(o.source)||!id(o.observation_id)||!hash(o.fact_revision)||!hash(o.identity_revision)||!id(detail.eventId)||!obj(state)||!eventId(state.latest_approval_id)||state.review_event_id!==detail.eventId||state.fact_revision!==o.fact_revision||state.identity_revision!==o.identity_revision)throw err("input","Recarga la revisión y aprobación.");
  if(!obj(input)||!["approved","revoked"].includes(input.decision)||!bounded(input.document,500)||!bounded(input.locator,500)||!bounded(input.reason,2000))throw err("input","Documento, localizador y motivo son obligatorios.");
  if(input.decision==="approved"&&(state.approval_writes_enabled!==true||detail.state!=="reviewed"))throw err("hold","Aprobación bloqueada hasta revisión completa y autorización del servidor.");
  if(input.decision==="revoked"&&state.last_decision?.decision!=="approved")throw err("input","No existe aprobación que revocar.");
  const d=await call("catalog_approval_append_v1",{p_source:o.source,p_id:o.observation_id,p_fact_revision:o.fact_revision,p_identity_revision:o.identity_revision,p_review_event:detail.eventId,p_expected_approval:state.latest_approval_id,p_decision:input.decision,p_document:input.document.trim(),p_locator:input.locator.trim(),p_reason:input.reason.trim()});
  if(!id(d.approval_id)||d.decision!==input.decision)throw err("contract","Decisión no confirmada.");
  return {approvalId:d.approval_id,decision:d.decision,estimateReady:false};
 }
 const count=x=>Number.isSafeInteger(x)&&x>=0;
 const stats=(x,expected)=>x===null?expected===0:obj(x)&&count(x.count)&&x.count===expected&&expected>0&&[x.min,x.median,x.max].every(n=>typeof n==="number"&&Number.isFinite(n)&&n>=0)&&x.min<=x.median&&x.median<=x.max;
 function validSummary(s){
  if(!obj(s)||!count(s.sample)||!count(s.scope_count)||s.sample>s.scope_count||s.not_included!==s.scope_count-s.sample||!count(s.known_collision_held)||s.known_collision_held>s.not_included||s.status!==(s.sample===0?"no_evidence":s.sample===1?"single_price":"range")||!count(s.raee_unknown)||s.raee_unknown>s.sample)return false;
  if(!stats(s.net,s.sample)||!stats(s.raee,s.sample-s.raee_unknown)||!stats(s.net_plus_raee,s.raee_unknown===0?s.sample:0))return false;
  if(s.net&&s.net.min<=0)return false;
  if(!Array.isArray(s.by_brand)||s.by_brand.length>s.sample||!Array.isArray(s.trace)||s.trace.length!==Math.min(s.sample,100)||s.trace_truncated!==(s.sample>100))return false;
  if(s.by_brand.some(b=>!obj(b)||!bounded(b.brand,200)||!count(b.sample)||b.sample<1||!count(b.raee_unknown)||b.raee_unknown>b.sample||!stats(b.net,b.sample)||!stats(b.raee,b.sample-b.raee_unknown)||!stats(b.net_plus_raee,b.raee_unknown===0?b.sample:0))||s.by_brand.reduce((n,b)=>n+b.sample,0)!==s.sample)return false;
  if(s.trace.some(t=>!obj(t)||!id(t.observation_id)||!id(t.approval_id)||!id(t.review_event_id)||!text(t.date))||new Set(s.trace.map(t=>t.observation_id)).size!==s.trace.length)return false;
  return true;
 }
 async function rangePreview(category,input){
  const q=buildAdvancedQuery(category,input);
  if(!q.unit||q.quantity===null||q.ageDays===null||!fieldsFor(category).every(k=>Object.hasOwn(q.attributes,k)))throw err("input","Completa unidad, cantidad, antigüedad y todos los atributos para consultar rangos.");
  const d=await call("catalog_range_preview_v1",{p_subcategory:category,p_query:q});
  if(d.status==="hold_disabled"&&d.purchase===null&&d.offer===null)return {status:d.status,estimateReady:false};
  if(!["preview_only","no_evidence"].includes(d.status)||d.policy_version!=="R06E-v1"||d.scope!=="classified_candidate_universe_current_snapshot"||d.as_of!==q.asOf||!validSummary(d.purchase)||!validSummary(d.offer)||d.status!==(d.purchase.sample+d.offer.sample>0?"preview_only":"no_evidence"))throw err("contract","Rango no válido. No se utilizará.");
  return {status:d.status,purchase:d.purchase,offer:d.offer,asOf:d.as_of,estimateReady:false};
 }
 const priorities=["first","complete","stale","reviewed","blocked","closed"];
 async function worklist(category,src=null,priority="pending",cursor=null){
  if(!fieldsFor(category)||src!==null&&!source(src)||!["pending","all",...priorities].includes(priority)||cursor!==null&&(!obj(cursor)||!candidateId(cursor.source,cursor.id)))throw err("input","Filtro de revisión inválido.");
  const d=await call("catalog_worklist_v1",{p_subcategory:category,p_source:src,p_priority:priority,p_after_source:cursor?.source??null,p_after_id:cursor?.id??null,p_limit:30});
  if(!obj(d.counts)||priorities.some(k=>!count(d.counts[k]))||typeof d.groups_truncated!=="boolean")throw err("contract","Resumen de revisión inválido.");
  checkPage({items:d.groups},x=>obj(x)&&source(x.source)&&priorities.includes(x.priority)&&(x.browse_value===null||value(x.browse_value))&&count(x.candidate_count)&&x.candidate_count>0,500);
  checkPage(d,x=>obj(x)&&candidateId(x.source,x.id)&&x.subcategory===category&&(src===null||x.source===src)&&priorities.includes(x.priority)&&(priority==="all"||priority==="pending"&&["first","complete","stale"].includes(x.priority)||priority===x.priority)&&(x.browse_value===null||value(x.browse_value))&&(x.priority==="blocked"?x.observation_id===null:id(x.observation_id))&&obj(x.suggested_attributes)&&x.estimate_ready===false,30);
  const items=d.items.map(x=>({source:x.source,id:x.id,subcategory:x.subcategory,parameter:x.browse_value,state:x.profile_state,priority:x.priority,observationId:x.observation_id,date:x.observation_date,suggestions:Object.fromEntries(Object.entries(x.suggested_attributes).filter(([k,v])=>fieldsFor(category).includes(k)&&value(v)))}));
  if(new Set(items.map(x=>JSON.stringify([x.source,x.id]))).size!==items.length)throw err("contract","Candidatos duplicados.");
  const next=d.next_cursor;
  if(next!==null&&(!obj(next)||!items.length||next.source!==items.at(-1).source||next.id!==items.at(-1).id))throw err("contract","Cursor inválido.");
  return {counts:d.counts,groups:d.groups,groupsTruncated:d.groups_truncated,items,next,estimateReady:false};
 }
 async function onelecPreflight(payload){
  const d=await call("catalog_onelec_preflight_v1",{p_batch:payload});
  if(!["new_batch","existing_batch","hash_conflict"].includes(d.status)||!hash(d.payload_revision)||d.history_rows!==payload.history.length||d.condition_rows!==payload.conditions.length||d.control_rows!==payload.control.length)throw err("contract","Comprobación de lote inválida.");
  return {status:d.status,revision:d.payload_revision,estimateReady:false};
 }
 async function onelecImport(payload,preflight){
  if(!obj(preflight)||preflight.status!=="new_batch"||!hash(preflight.revision))throw err("input","Comprueba primero el nuevo lote.");
  const d=await call("catalog_onelec_import_v1",{p_batch:payload,p_payload_revision:preflight.revision});
  if(!id(d.batch_id)||typeof d.existing_batch!=="boolean"||!count(d.new_facts)||!count(d.source_rows)||d.new_facts>d.source_rows||d.existing_batch&&(d.new_facts!==0||d.source_rows!==0)||!d.existing_batch&&d.source_rows!==payload.history.length+payload.conditions.length)throw err("contract","Importación no confirmada; verifica el lote antes de repetir.");
  return {batchId:d.batch_id,existing:d.existing_batch,newFacts:d.new_facts,sourceRows:d.source_rows,estimateReady:false};
 }
 return {open,close,invalidate,options,candidates,observations,detail,saveDraft,saveEvidence,approvalStatus,appendApproval,rangePreview,worklist,onelecPreflight,onelecImport};
}
