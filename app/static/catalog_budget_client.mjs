// R06B: fail-closed RPC client. Session gate is visual only; all authorization is enforced by server RPCs.
import {buildReviewEvidence,buildAdvancedQuery} from "./catalog_documentary_review.mjs";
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
 return {open,close,invalidate,options,candidates,observations,detail,saveDraft,saveEvidence};
}
