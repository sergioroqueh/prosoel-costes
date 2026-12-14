// R06B: live pilot workspace. No demo fallback, no estimations, no final approvals.
import {createCatalogClient} from "./catalog_budget_client.mjs";
import {previewModel} from "./catalog_budget_preview.mjs";
import {mountDocumentaryEditor,mountAdvancedFilters} from "./catalog_documentary_ui.mjs";
import {buildAdvancedQuery} from "./catalog_documentary_review.mjs";
export function initBudgetCatalogLive({container,client,canOpen,fieldsFor}){
 const api=createCatalogClient({client,canOpen}), m=previewModel;
 let mounted=false,serial=0,selected=null,next=null,locatorNext=null,detail=null,filter=null,busy=false;
 const q=id=>container.querySelector("#"+id);
 const el=(name,t)=>{const n=document.createElement(name);if(t!==undefined)n.textContent=String(t);return n;};
 const text=(x,fallback="No consta")=>x===null||x===undefined||x===""?fallback:String(x);
 function close(){serial++;api.close();mounted=false;selected=next=locatorNext=detail=filter=null;busy=false;container.replaceChildren();container.classList.add("hidden");}
 function clearDetail(){detail=null;q("liveDetail").replaceChildren();q("liveDetail").classList.add("hidden");}
 function clearObservations(){selected=null;locatorNext=null;q("liveObservations").replaceChildren();q("liveObsMore").classList.add("hidden");clearDetail();}
 function valid(token){return mounted&&canOpen()&&token===serial;}
 function begin(){api.invalidate();return ++serial;}
 function status(t){q("liveStatus").textContent=t;}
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
   const editor=mountDocumentaryEditor(panel,{detail:d,subcategory:category,fields:fieldsFor(category)||[],labels:m.labels});
   const label=el("label","Notas o motivo de revisión");label.htmlFor=notes.id;
   const decision=el("select");decision.id="liveDecision";setOptions(decision,[["draft","Guardar borrador"],["reviewed","Registrar revisión documental"],["conflict","Marcar conflicto"],["rejected","Rechazar observación"]]);
   const dl=el("label","Decisión");dl.htmlFor=decision.id;
   panel.append(label,notes,dl,decision,button("Guardar revisión",async()=>{
    if(!detail||busy)return;
    const saveToken=begin(),original=detail;lockSave(true);status("Guardando revisión…");
    try{await api.saveEvidence(original,editor.read(notes.value),decision.value);if(!valid(saveToken))return;lockSave(false);await loadDetail(locator);}
    catch(e){if(valid(saveToken)){lockSave(false);if(e.code==="conflict"){clearDetail();status("Conflicto de versión. Vuelve a abrir la observación.");}else error(e,saveToken);}}
   }),el("p","La revisión documental exige todos los atributos mínimos y evidencia explícita. No habilita estimaciones ni aprueba precios."));
   status("Observación cargada. Sin estimación automática.");
  }catch(e){error(e,token);}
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
  const cursor=append?next:null,token=begin();clearObservations();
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
 async function options(){
  if(busy)return;const token=begin();clearObservations();q("liveRows").replaceChildren();q("liveMore").classList.add("hidden");q("liveParam").disabled=true;
  const category=q("liveSub").value,s=q("liveSource").value||null;
  filter={subcategory:category,s,browse:null,reviewQuery:null};
  mountAdvancedFilters(q("liveAdvanced"),{subcategory:category,fields:fieldsFor(category)||[],labels:m.labels,onApply:input=>{if(busy||!filter||q("liveParam").disabled||filter.subcategory!==category)return;try{const reviewQuery=buildAdvancedQuery(category,input);filter={...filter,reviewQuery};loadRows();}catch(e){status(e.message);}},onReset:()=>{if(busy||!filter||q("liveParam").disabled)return;filter={...filter,reviewQuery:null};loadRows();}});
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
  container.innerHTML='<header class="lga-head catalog-head"><div><span class="lga-kicker">OFICINA TÉCNICA · HERRAMIENTAS</span><h2>Catálogo para presupuestar</h2><p>Banco privado · revisión de observaciones</p></div><span class="lga-private">Piloto</span></header><div class="catalog-notice"><strong>Estimaciones bloqueadas</strong><span>Consulta de candidatos y observaciones originales. Los importes registrados no son estimaciones aprobadas.</span></div><section class="catalog-panel"><div class="catalog-fields"><label for="liveSub">Material<select id="liveSub"></select></label><label for="liveSource">Origen<select id="liveSource"><option value="">Ambas fuentes</option><option value="compra">Compras</option><option value="oferta">Ofertas</option></select></label><label for="liveParam"><span id="liveParamLabel">Parámetro</span><select id="liveParam" disabled></select></label></div><details class="catalog-details"><summary>Características requeridas para estimar</summary><ul id="liveRequired"></ul></details><div id="liveAdvanced"></div><p id="liveStatus" role="status" aria-live="polite"></p><div class="catalog-table-wrap"><table class="catalog-table"><thead><tr><th>Material</th><th>Parámetro</th><th>Origen</th><th>Estado técnico</th><th>Acción</th></tr></thead><tbody id="liveRows"></tbody></table></div><button id="liveMore" type="button" class="secondary-button hidden">Más candidatos</button></section><div class="catalog-summary"><section class="catalog-panel"><span>Compras PROSOEL</span><b>— €</b><small>Sin estimación aprobada</small></section><section class="catalog-panel"><span>Ofertas comerciales</span><b>— €</b><small>Sin estimación aprobada</small></section></div><section class="catalog-panel"><h3>Observaciones de la referencia seleccionada</h3><div id="liveObservations"></div><button id="liveObsMore" class="secondary-button hidden" type="button">Más observaciones</button></section><section id="liveDetail" class="catalog-panel hidden"></section>';
  const sub=q("liveSub");
  for(const [family,label] of Object.entries(m.families)){const group=el("optgroup");group.label=label;for(const c of m.catalog.filter(c=>c.family===family)){const o=el("option",c.label);o.value=c.id;group.append(o);}sub.append(group);}
  sub.addEventListener("change",options);q("liveSource").addEventListener("change",options);
  q("liveParam").addEventListener("change",()=>{if(!filter||busy)return;filter={...filter,browse:q("liveParam").value?JSON.parse(q("liveParam").value):null};loadRows();});
  q("liveMore").addEventListener("click",()=>loadRows(true));
  q("liveObsMore").addEventListener("click",()=>{if(selected&&locatorNext)loadObservations(selected,true);});
  options();return true;
 }
 return {open,close};
}
