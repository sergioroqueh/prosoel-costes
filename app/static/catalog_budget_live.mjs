// R06E: live pilot workspace. Server-gated approvals and preview-only ranges; no demo fallback.
import {createCatalogClient} from "./catalog_budget_client.mjs";
import {previewModel} from "./catalog_budget_preview.mjs";
import {mountDocumentaryEditor,mountAdvancedFilters} from "./catalog_documentary_ui.mjs";
import {buildAdvancedQuery} from "./catalog_documentary_review.mjs";
import {inspectOnelecPayload} from "./catalog_onelec_payload.mjs";
export function initBudgetCatalogLive({container,client,canOpen,fieldsFor}){
 const api=createCatalogClient({client,canOpen}), m=previewModel;
 let mounted=false,serial=0,selected=null,next=null,locatorNext=null,detail=null,filter=null,busy=false,rangeEpoch=0,workCursor=null,workItems=[],onelec=null,importEpoch=0;
 const q=id=>container.querySelector("#"+id);
 const el=(name,t)=>{const n=document.createElement(name);if(t!==undefined)n.textContent=String(t);return n;};
 const text=(x,fallback="No consta")=>x===null||x===undefined||x===""?fallback:String(x);
 function close(){serial++;rangeEpoch++;importEpoch++;workCursor=null;workItems=[];onelec=null;api.close();mounted=false;selected=next=locatorNext=detail=filter=null;busy=false;container.replaceChildren();container.classList.add("hidden");}
 function clearDetail(){detail=null;q("liveDetail").replaceChildren();q("liveDetail").classList.add("hidden");}
 function clearObservations(){selected=null;locatorNext=null;q("liveObservations").replaceChildren();q("liveObsMore").classList.add("hidden");clearDetail();}
 function valid(token){return mounted&&canOpen()&&token===serial;}
 function begin(){api.invalidate();return ++serial;}
 function status(t){q("liveStatus").textContent=t;}
 function clearRanges(){rangeEpoch++;for(const id of ["livePurchaseRange","liveOfferRange"]){const node=q(id);if(node)node.replaceChildren(el("b","— €"),el("small","Sin estimación aprobada"));}if(q("liveRangeStatus"))q("liveRangeStatus").textContent="";}
 function lockSave(value){busy=value;for(const id of ["liveSub","liveSource","liveParam","liveMore","liveObsMore"]){const n=q(id);if(n)n.disabled=value;}}
 function error(e,token){if(!valid(token))return;if(e.code==="denied"){close();return;}status(e.message||"No se pudo completar la consulta.");}
 function button(label,fn){const b=el("button",label);b.type="button";b.className="secondary-button";b.addEventListener("click",()=>{if(!canOpen()){close();return;}if(!busy)fn();});return b;}
 function setOptions(node,rows){node.replaceChildren();for(const [v,label] of rows){const o=el("option",label);o.value=v;node.append(o);}}
 function factsPanel(o){
  const f=o.fact,offer=o.source==="offer",p=el("dl");p.className="catalog-facts";
  const pairs=[["Origen",offer?"Oferta comercial":"Compra histórica"],["Descripción",offer?f.fact?.description:f.corrected_description||f.description_original],["Proveedor",offer?f.provider:f.supplier],["Marca indicada (sin confirmar)",offer?f.brand:f.manufacturer],["Referencia indicada",offer?f.reference:f.supplier_reference],["Fecha",o.observation_date],["Unidad documentada",offer?f.unit:null],["Cantidad del documento",offer?f.fact?.quantity:f.quantity],["Neto registrado, no estimación",f.net==null?null:text(f.net)+" €"],["RAEE registrado por separado",offer&&f.raee!=null?text(f.raee)+" €":null],["Validez de oferta",offer?f.valid_until:null],["Elegibilidad de origen",o.source_eligible?"Candidata; falta aprobación":"Bloqueada"]];
  const provenance=offer&&Array.isArray(f.provenance)?f.provenance:[{file:f.source_file,row:f.source_row}];
  for(const [k,v] of pairs){p.append(el("dt",k),el("dd",text(v)));}
  for(const src of provenance){p.append(el("dt","Documento y localizador"),el("dd",text(src.file)+" · "+text(src.sheet,"fila")+" "+text(src.row)));}
  return p;
 }
 async function loadDetail(locator){
  const token=begin();clearDetail();status("Cargando observación…");
  try{
   const d=await api.detail(locator);if(!valid(token))return;detail=d;
   const panel=q("liveDetail");panel.classList.remove("hidden");panel.append(el("h3","Observación original"),factsPanel(d.observation),el("p","Revisión: "+d.state+" · Estimación no habilitada"));
   const history=el("details"),sum=el("summary","Historial de revisión ("+d.history.length+")");history.append(sum);
   for(const event of d.history)history.append(el("p",text(event.reviewed_at)+" · "+text(event.decision)+" · "+text(event.evidence?.notes,"Sin notas")));
   panel.append(history);
   const notes=el("textarea");notes.maxLength=4000;notes.rows=4;notes.id="liveNotes";notes.value=d.state!=="stale"&&typeof d.latestEvent?.evidence?.notes==="string"?d.latestEvent.evidence.notes:"";
   const category=selected?.subcategory||filter?.subcategory;
   const editor=mountDocumentaryEditor(panel,{detail:d,subcategory:category,fields:fieldsFor(category)||[],labels:m.labels,suggestions:selected?.observationId===d.observation.observation_id&&(selected.source==="compra"?"purchase":"offer")===d.observation.source?selected.suggestions:{}});
   const label=el("label","Notas o motivo de revisión");label.htmlFor=notes.id;
   const decision=el("select");decision.id="liveDecision";setOptions(decision,[["draft","Guardar borrador"],["reviewed","Registrar revisión documental"],["conflict","Marcar conflicto"],["rejected","Rechazar observación"]]);
   const dl=el("label","Decisión");dl.htmlFor=decision.id;
   panel.append(label,notes,dl,decision,button("Guardar revisión",async()=>{
    if(!detail||busy)return;
    const saveToken=begin(),original=detail;clearRanges();lockSave(true);status("Guardando revisión…");
    try{await api.saveEvidence(original,editor.read(notes.value),decision.value);if(!valid(saveToken))return;clearWorklist();lockSave(false);await loadDetail(locator);}
    catch(e){if(valid(saveToken)){lockSave(false);if(e.code==="conflict"){clearDetail();status("Conflicto de versión. Vuelve a abrir la observación.");}else error(e,saveToken);}}
   }),el("p","La revisión documental exige todos los atributos mínimos y evidencia explícita. No habilita estimaciones ni aprueba precios."));
   const approvalPanel=el("section");approvalPanel.className="catalog-panel";approvalPanel.id="liveApprovalPanel";approvalPanel.append(el("h3","Aprobación independiente"),el("p","Revisado no significa aprobado. La decisión se registra sobre la revisión guardada, no sobre cambios sin guardar."),button("Consultar estado de aprobación",()=>loadApproval(d,locator,approvalPanel)));panel.append(approvalPanel);
   status("Observación cargada. Sin estimación automática.");
  }catch(e){error(e,token);}
 }
 async function loadApproval(d,locator,panel){
  const token=begin();panel.replaceChildren(el("h3","Aprobación independiente"),el("p","Consultando estado…"));
  try{
   const a=await api.approvalStatus(d);if(!valid(token))return;
   const stateLabels={pending:"Pendiente",stale:"Obsoleta",approved:"Aprobada para piloto",revoked:"Revocada"};
   panel.replaceChildren(el("h3","Aprobación independiente"),el("p","Estado: "+stateLabels[a.state]),el("p",a.approval_writes_enabled?"Servidor habilitado para decisiones piloto.":"Aprobaciones nuevas desactivadas por el servidor."));
   if(a.last_decision){panel.append(el("p","Última decisión: "+text(a.last_decision.document)+" · "+text(a.last_decision.locator)+" · "+text(a.last_decision.reason)));}
   const canApprove=a.approval_writes_enabled&&d.state==="reviewed",canRevoke=a.last_decision?.decision==="approved";
   if(!canApprove&&!canRevoke){panel.append(button("Actualizar estado",()=>loadApproval(d,locator,panel)));return;}
   const inputs={};
   for(const [k,label,max] of [["document","Documento de comprobación final",500],["locator","Localizador",500],["reason","Motivo de la decisión",2000]]){
    const wrapper=el("label",label),n=el(k==="reason"?"textarea":"input");n.id="approval-"+k;n.maxLength=max;wrapper.htmlFor=n.id;wrapper.append(n);panel.append(wrapper);inputs[k]=n;
   }
   const confirm=el("input");confirm.type="checkbox";confirm.id="approval-confirm";
   const check=el("label");check.className="catalog-check";check.append(confirm,el("span","He comprobado la evidencia guardada, restricciones, comparabilidad y procedencia."));panel.append(check);
   const save=async decision=>{
    if(!confirm.checked){status("Confirma explícitamente la decisión sobre la evidencia guardada.");return;}
    const writeToken=begin();clearRanges();lockSave(true);status("Registrando decisión…");
    try{await api.appendApproval(d,a,{decision,...Object.fromEntries(Object.entries(inputs).map(([k,n])=>[k,n.value]))});if(!valid(writeToken))return;lockSave(false);await loadDetail(locator);}
    catch(e){if(valid(writeToken)){lockSave(false);if(e.code==="conflict"){clearDetail();status("Conflicto de versión. Vuelve a abrir la observación.");}else error(e,writeToken);}}
   };
   if(canApprove)panel.append(button("Registrar aprobación piloto",()=>save("approved")));
   if(canRevoke)panel.append(button("Revocar aprobación",()=>save("revoked")));
   panel.append(el("p","La aprobación no activa rangos ni convierte esta observación en un precio de presupuesto definitivo."));
  }catch(e){if(valid(token)){panel.replaceChildren(el("h3","Aprobación independiente"),el("p",e.message),button("Reintentar",()=>loadApproval(d,locator,panel)));error(e,token);}}
 }
 const euros=v=>new Intl.NumberFormat("es-ES",{style:"currency",currency:"EUR",minimumFractionDigits:2,maximumFractionDigits:4}).format(v);
 function renderRange(id,s,source){
  const node=q(id);node.replaceChildren();
  node.append(el("b",s.net?(s.sample===1?euros(s.net.min):euros(s.net.min)+" – "+euros(s.net.max)):"— €"));
  node.append(el("small",s.sample===0?"Sin evidencia aprobada comparable":s.sample===1?"Una referencia; no es un rango":"Mediana: "+euros(s.net.median)));
  node.append(el("p",s.sample+" productos incluidos de "+s.scope_count+" candidatos de la categoría. "+s.known_collision_held+" retenidos por identidad."));
  if(s.raee)node.append(el("small","RAEE separado: "+euros(s.raee.min)+" – "+euros(s.raee.max)));
  if(s.raee_unknown)node.append(el("small","RAEE desconocido en "+s.raee_unknown+" observaciones."));
  if(s.net_plus_raee)node.append(el("small","Neto + RAEE: "+euros(s.net_plus_raee.min)+" – "+euros(s.net_plus_raee.max)));
  if(s.by_brand.length){const brands=el("details");brands.append(el("summary","Desglose por fabricante"));for(const b of s.by_brand)brands.append(el("p",b.brand+" · "+b.sample+" · "+euros(b.net.min)+" – "+euros(b.net.max)+" · mediana "+euros(b.net.median)));node.append(brands);}
  if(s.trace.length){const trace=el("details");trace.append(el("summary","Trazabilidad ("+s.trace.length+(s.trace_truncated?" de "+s.sample:"")+")"));for(const t of s.trace)trace.append(button(t.date+" · observación "+t.observation_id,()=>loadDetail({source,id:t.observation_id})));node.append(trace);}
 }
 async function requestRange(category,input){
  if(busy||!filter||q("liveParam").disabled||filter.subcategory!==category)return;
  clearRanges();const token=begin(),currentRange=rangeEpoch;clearObservations();
  q("liveRangeStatus").textContent="Consultando vista previa privada…";
  try{
   const r=await api.rangePreview(category,input);if(!valid(token)||currentRange!==rangeEpoch)return;
   if(r.status==="hold_disabled"){q("liveRangeStatus").textContent="Rangos desactivados por el servidor.";return;}
   renderRange("livePurchaseRange",r.purchase,"purchase");renderRange("liveOfferRange",r.offer,"offer");
   q("liveRangeStatus").textContent="Vista previa de material a "+r.asOf+" · ambas fuentes · perfil completo · no es un precio aprobado de presupuesto.";
  }catch(e){if(valid(token)&&currentRange===rangeEpoch){q("liveRangeStatus").textContent=e.message;error(e,token);}}
 }
 async function loadObservations(candidate,append=false){
  const old=append?locatorNext:null,token=begin();clearDetail();
  if(!append){clearObservations();selected=candidate;}
  q("liveObsMore").classList.add("hidden");status("Cargando observaciones…");
  try{
   const page=await api.observations(candidate,old);if(!valid(token))return;
   const list=q("liveObservations");
   for(const o of page.items)list.append(button(text(o.date,"Sin fecha")+" · "+(o.eligible?"Candidata":"Bloqueada")+" · "+o.id,()=>loadDetail(o)));
   locatorNext=page.next;q("liveObsMore").classList.toggle("hidden",!locatorNext);status("Selecciona una observación para revisar su procedencia.");
  }catch(e){error(e,token);}
 }
 async function loadRows(append=false){
  if(!filter||busy)return;
  const cursor=append?next:null,token=begin();clearRanges();clearObservations();
  if(!append){next=null;q("liveRows").replaceChildren();}
  q("liveMore").classList.add("hidden");status("Buscando candidatos…");
  try{
   const page=await api.candidates({...filter,cursor});if(!valid(token))return;
   for(const r of page.items){const tr=el("tr");for(const v of [m.byId(r.subcategory)?.label??r.subcategory,r.parameter,r.source==="compra"?"Compra":"Oferta",r.state==="incompleto"?"Incompleto":"Perfil mínimo"])tr.append(el("td",v));const td=el("td");td.append(button("Ver observaciones",()=>loadObservations(r)));tr.append(td);q("liveRows").append(tr);}
   next=page.next;q("liveMore").classList.toggle("hidden",!next);
   status(q("liveRows").children.length+(filter.reviewQuery?" candidatos con evidencia revisada. No son precios aprobados.":" candidatos cargados. No son materiales aprobados."));
   if(!q("liveRows").children.length)status(filter.reviewQuery?"No hay evidencia revisada que cumpla estos filtros. Vuelve a todos los candidatos para completar fichas.":"No hay candidatos con este parámetro. No se extrapolan precios.");
  }catch(e){error(e,token);}
 }
 const priorityLabels={first:"Perfil mínimo detectado",complete:"Completar atributos",stale:"Revisión obsoleta",reviewed:"Revisada",blocked:"Bloqueada",closed:"Rechazo/conflicto registrado"};
 function clearWorklist(){
  workCursor=null;workItems=[];
  if(q("liveWorkItems"))q("liveWorkItems").replaceChildren();
  if(q("liveWorkSummary"))q("liveWorkSummary").textContent="Actualiza la cola para consultar su estado.";
  if(q("liveWorkMore"))q("liveWorkMore").classList.add("hidden");
 }
 async function loadWorklist(append=false){
  if(busy||!filter||q("liveParam").disabled)return;
  const category=filter.subcategory,src=filter.s,priority=q("liveWorkPriority").value,cursor=append?workCursor:null,token=begin();
  if(!append){clearWorklist();clearObservations();clearRanges();}
  q("liveWorkSummary").textContent="Consultando cola privada…";q("liveWorkMore").classList.add("hidden");
  try{
   const r=await api.worklist(category,src,priority,cursor);if(!valid(token))return;
   const known=new Set(workItems.map(x=>JSON.stringify([x.source,x.id])));
   for(const item of r.items){const key=JSON.stringify([item.source,item.id]);if(known.has(key))throw Error("Cola modificada: actualiza desde el inicio.");known.add(key);workItems.push(item);}
   const summary=q("liveWorkSummary");summary.replaceChildren(el("p",Object.entries(r.counts).map(([k,n])=>(priorityLabels[k]||k)+": "+n).join(" · ")));
   const groups=el("details");groups.append(el("summary","Grupos por parámetro y origen"+(r.groupsTruncated?" (primeros 500)":"")));
   for(const g of r.groups)groups.append(el("p",(g.source==="compra"?"Compra":"Oferta")+" · "+text(g.browse_value,"Sin parámetro")+" · "+priorityLabels[g.priority]+": "+g.candidate_count));summary.append(groups);
   const list=q("liveWorkItems");list.replaceChildren();
   for(const item of workItems){
    const row=el("div");row.className="catalog-doc-field";row.append(el("strong",(item.source==="compra"?"Compra":"Oferta")+" · "+text(item.parameter,"Sin parámetro")+" · "+priorityLabels[item.priority]));
    row.append(el("p",item.observationId?("Última observación "+item.date):"Sin última observación inequívoca/navegable. Resolver en revisión de origen."));
    if(item.observationId)row.append(button("Revisar última observación",()=>{clearObservations();selected=item;loadDetail({source:item.source==="compra"?"purchase":"offer",id:item.observationId});}));
    list.append(row);
   }
   if(!workItems.length)list.append(el("p","No hay fichas en esta prioridad."));
   workCursor=r.next;q("liveWorkMore").classList.toggle("hidden",!workCursor);
  }catch(e){if(valid(token)){clearWorklist();q("liveWorkSummary").textContent=e.message;error(e,token);}}
 }
 function madridDate(){const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Europe/Madrid",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());return ["year","month","day"].map(k=>parts.find(p=>p.type===k).value).join("-");}
 function clearOnelec(){onelec=null;importEpoch++;q("onelecConfirm").checked=false;q("onelecCommit").disabled=true;q("onelecCheck").disabled=true;}
 async function chooseOnelec(file){
  if(busy)return;clearOnelec();const ticket=importEpoch;const panel=q("onelecStatus");panel.textContent="";
  if(!file)return;
  try{
   if(file.size>1500000)throw Error("El JSON supera 1,5 MB.");
   const raw=await file.text();if(!mounted||!canOpen()||ticket!==importEpoch)return;
   onelec=inspectOnelecPayload(raw,madridDate());
   const x=onelec.summary;
   panel.textContent="Validado localmente: "+x.input_rows+" precios de origen, "+x.unique_observations+" hechos de precio distintos en el lote, "+x.terms+" condiciones, "+x.controls+" controles PDF. Duplicados dentro del lote: "+x.exact_duplicates+". No se ha enviado nada todavía.";
   q("onelecCheck").disabled=false;
  }catch(e){if(mounted&&ticket===importEpoch)panel.textContent=e.message;}
 }
 async function checkOnelec(){
  if(!onelec||busy)return;const ticket=importEpoch,token=begin(),original=onelec;
  q("onelecConfirm").checked=false;q("onelecCommit").disabled=true;q("onelecStatus").textContent="Comprobando huellas en el banco privado…";
  try{
   const preflight=await api.onelecPreflight(original.payload);if(!valid(token)||ticket!==importEpoch)return;
   original.preflight=preflight;
   q("onelecStatus").textContent=preflight.status==="existing_batch"?"El lote exacto ya está en el banco. No es necesario importarlo.":preflight.status==="hash_conflict"?"Conflicto: mismas huellas declaradas con contenido distinto. No se permite importar.":"Lote nuevo según la comprobación. La importación repetirá las validaciones y deduplicará hechos. Confirma la revisión del PDF y Excel.";
   q("onelecCommit").disabled=preflight.status!=="new_batch";
  }catch(e){if(valid(token)&&ticket===importEpoch){original.preflight=null;q("onelecStatus").textContent=e.message;error(e,token);}}
 }
 async function commitOnelec(){
  if(!onelec||busy||!q("onelecConfirm").checked||onelec.preflight?.status!=="new_batch")return;
  const original=onelec,token=begin();clearRanges();clearObservations();clearWorklist();lockSave(true);
  q("onelecFile").disabled=q("onelecCheck").disabled=q("onelecCommit").disabled=q("onelecConfirm").disabled=true;
  q("onelecStatus").textContent="Importación explícita en curso…";
  try{
   const r=await api.onelecImport(original.payload,original.preflight);if(!valid(token))return;
   clearOnelec();q("onelecFile").value="";
   q("onelecStatus").textContent=r.existing?"Lote ya existente: ninguna fila añadida.":"Lote registrado. "+r.newFacts+" hechos nuevos, "+r.sourceRows+" procedencias. Sin aprobación de precios.";
   lockSave(false);q("onelecFile").disabled=q("onelecConfirm").disabled=false;options();
  }catch(e){if(valid(token)){original.preflight=null;lockSave(false);q("onelecFile").disabled=q("onelecConfirm").disabled=q("onelecCheck").disabled=false;q("onelecCommit").disabled=true;q("onelecConfirm").checked=false;q("onelecStatus").textContent=e.message+" Comprueba el lote otra vez antes de repetir.";error(e,token);}}
 }
 async function options(){
  if(busy)return;const token=begin();clearWorklist();clearRanges();clearObservations();q("liveRows").replaceChildren();q("liveMore").classList.add("hidden");q("liveParam").disabled=true;
  const category=q("liveSub").value,s=q("liveSource").value||null;
  filter={subcategory:category,s,browse:null,reviewQuery:null};
  mountAdvancedFilters(q("liveAdvanced"),{subcategory:category,fields:fieldsFor(category)||[],labels:m.labels,onApply:input=>{if(busy||!filter||q("liveParam").disabled||filter.subcategory!==category)return;try{const reviewQuery=buildAdvancedQuery(category,input);filter={...filter,reviewQuery};loadRows();}catch(e){status(e.message);}},onReset:()=>{if(busy||!filter||q("liveParam").disabled)return;filter={...filter,reviewQuery:null};loadRows();},onPreview:input=>requestRange(category,input),onChange:clearRanges});
  const c=m.byId(category);q("liveParamLabel").textContent=c?.parameter??"Parámetro";
  q("liveRequired").replaceChildren(...(fieldsFor(category)||[]).map(k=>el("li",m.labels[k]||k)));
  status("Cargando parámetros del banco privado…");
  try{
   const data=await api.options(category,s);if(!valid(token))return;
   setOptions(q("liveParam"),[["","Todos"],...data.items.map(o=>[JSON.stringify(o.value),text(o.value)+" ("+o.count+")"])]);
   q("liveParam").disabled=false;await loadRows();
  }catch(e){error(e,token);}
 }
 function open(){
  if(mounted)return true;
  if(!api.open()){close();return false;}
  mounted=true;container.classList.remove("hidden");
  container.innerHTML='<header class="lga-head catalog-head"><div><span class="lga-kicker">OFICINA TÉCNICA · HERRAMIENTAS</span><h2>Catálogo para presupuestar</h2><p>Banco privado · revisión de observaciones</p></div><span class="lga-private">Piloto</span></header><div class="catalog-notice"><strong>Estimaciones bloqueadas</strong><span>Consulta de candidatos y observaciones originales. Los importes registrados no son estimaciones aprobadas.</span></div><section class="catalog-panel"><div class="catalog-fields"><label for="liveSub">Material<select id="liveSub"></select></label><label for="liveSource">Origen<select id="liveSource"><option value="">Ambas fuentes</option><option value="compra">Compras</option><option value="oferta">Ofertas</option></select></label><label for="liveParam"><span id="liveParamLabel">Parámetro</span><select id="liveParam" disabled></select></label></div><details class="catalog-details"><summary>Características requeridas para estimar</summary><ul id="liveRequired"></ul></details><div id="liveAdvanced"></div><details class="catalog-details"><summary>Cola de revisión asistida</summary><label>Prioridad<select id="liveWorkPriority"><option value="pending">Pendientes</option><option value="first">Perfil mínimo detectado</option><option value="complete">Completar atributos</option><option value="stale">Obsoletas</option><option value="reviewed">Revisadas</option><option value="blocked">Bloqueadas</option><option value="closed">Rechazo/conflicto registrado</option><option value="all">Todas</option></select></label><button id="liveWorkLoad" type="button" class="secondary-button">Actualizar cola</button><div id="liveWorkSummary"></div><div id="liveWorkItems" class="catalog-document-grid"></div><button id="liveWorkMore" type="button" class="secondary-button hidden">Más fichas</button></details><p id="liveStatus" role="status" aria-live="polite"></p><div class="catalog-table-wrap"><table class="catalog-table"><thead><tr><th>Material</th><th>Parámetro</th><th>Origen</th><th>Estado técnico</th><th>Acción</th></tr></thead><tbody id="liveRows"></tbody></table></div><button id="liveMore" type="button" class="secondary-button hidden">Más candidatos</button></section><p id="liveRangeStatus" role="status" aria-live="polite"></p><div class="catalog-summary"><section class="catalog-panel"><span>Compras PROSOEL</span><div id="livePurchaseRange"><b>— €</b><small>Sin estimación aprobada</small></div></section><section class="catalog-panel"><span>Ofertas comerciales</span><div id="liveOfferRange"><b>— €</b><small>Sin estimación aprobada</small></div></section></div><section class="catalog-panel"><h3>Observaciones de la referencia seleccionada</h3><div id="liveObservations"></div><button id="liveObsMore" class="secondary-button hidden" type="button">Más observaciones</button></section><section id="liveDetail" class="catalog-panel hidden"></section><section class="catalog-panel"><details class="catalog-details"><summary>Incorporar nueva oferta Onelec</summary><p>Prepara el JSON local desde el Excel y PDF originales con el lector validado. No se suben archivos PDF ni se envía el JSON hasta pulsar comprobar. La importación no aprueba precios.</p><label>JSON privado preparado<input id="onelecFile" type="file" accept=".json,application/json"></label><p id="onelecStatus" role="status" aria-live="polite"></p><button id="onelecCheck" type="button" class="secondary-button" disabled>Comprobar lote</button><label class="catalog-check"><input id="onelecConfirm" type="checkbox"><span>He contrastado los datos con el PDF y autorizo incorporar este lote al banco de ofertas.</span></label><button id="onelecCommit" type="button" class="secondary-button" disabled>Importar lote</button></details></section>';
  const sub=q("liveSub");
  for(const [family,label] of Object.entries(m.families)){const group=el("optgroup");group.label=label;for(const c of m.catalog.filter(c=>c.family===family)){const o=el("option",c.label);o.value=c.id;group.append(o);}sub.append(group);}
  sub.addEventListener("change",options);q("liveSource").addEventListener("change",options);
  q("liveParam").addEventListener("change",()=>{if(!filter||busy)return;filter={...filter,browse:q("liveParam").value?JSON.parse(q("liveParam").value):null};loadRows();});
  q("liveMore").addEventListener("click",()=>loadRows(true));
  q("liveObsMore").addEventListener("click",()=>{if(selected&&locatorNext)loadObservations(selected,true);});
  q("liveWorkLoad").addEventListener("click",()=>loadWorklist());q("liveWorkMore").addEventListener("click",()=>loadWorklist(true));q("liveWorkPriority").addEventListener("change",()=>{if(!busy){begin();clearWorklist();}});
  q("onelecFile").addEventListener("change",()=>chooseOnelec(q("onelecFile").files[0]));q("onelecCheck").addEventListener("click",checkOnelec);q("onelecCommit").addEventListener("click",commitOnelec);
  options();return true;
 }
 return {open,close};
}
