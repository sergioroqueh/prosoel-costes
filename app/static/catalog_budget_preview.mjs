// R06A: synthetic-only catalog workspace. No requests, persistence, price data or approvals.
function createCatalogPreview(){
 const definitions=[
 ["iluminacion","downlight","Downlights","Potencia (W)",[5,10,15]],
 ["iluminacion","panel","Paneles LED","Potencia (W)",[24,36]],
 ["iluminacion","pantalla_estanca","Pantallas estancas","Potencia (W)",[20,40]],
 ["iluminacion","campana","Campanas industriales","Potencia (W)",[100,150]],
 ["iluminacion","proyector","Proyectores","Potencia (W)",[30,50]],
 ["iluminacion","emergencia","Emergencias","Flujo (lm)",[150,200]],
 ["aparamenta","magnetotermico","Magnetotérmicos","Intensidad (A)",[10,16,25]],
 ["aparamenta","diferencial","Diferenciales","Intensidad (A)",[25,40,63]],
 ["aparamenta","combinado","Protecciones combinadas","Intensidad (A)",[16,25]],
 ["aparamenta","fusible","Fusibles","Intensidad (A)",[32,63]],
 ["aparamenta","contactor","Contactores","Intensidad (A)",[25,40]],
 ["cables","energia","Cables de energía","Conductores y sección",["3G2.5","3X2.5","5G6"]],
 ["canalizaciones","tubo_corrugado","Tubos corrugados","Diámetro (mm)",[20,25,32]],
 ["canalizaciones","tubo_rigido","Tubos rígidos","Diámetro (mm)",[20,25]],
 ["canalizaciones","bandeja","Bandejas","Dimensiones (mm)",["100X60","200X60"]],
 ["mecanismos","enchufe","Enchufes y bases","Tipo",["SCHUKO","CEE"]],
 ["telecomunicaciones","conectividad","Conectividad","Categoría",["6","6A"]],
 ["puesta_tierra","tierra","Puesta a tierra","Sección (mm²)",[16,35]]
 ];
 const families={iluminacion:"Iluminación",aparamenta:"Protecciones y aparamenta",cables:"Cableado",canalizaciones:"Canalizaciones",mecanismos:"Mecanismos",telecomunicaciones:"Telecomunicaciones",puesta_tierra:"Puesta a tierra"};
 const labels={power_w:"Potencia (W)",lumens:"Flujo (lm)",cct_k:"Temperatura de color (K)",ip:"IP",mounting:"Montaje",dimensions_token:"Dimensiones",autonomy_h:"Autonomía (h)",poles:"Polos",current_a:"Intensidad (A)",curve:"Curva",breaking_ka:"Poder de corte (kA)",breaking_standard:"Norma de corte",sensitivity_ma:"Sensibilidad (mA)",rcd_type:"Tipo diferencial",cable_type:"Tipo de cable",conductors_section:"Conductores y sección",cable_grade:"Grado de cable",conductor_material:"Material conductor",cpr_class:"Clase CPR",diameter_mm:"Diámetro (mm)",resistance_n:"Resistencia (N)",material:"Material",fuse_class:"Clase fusible",fuse_size:"Formato fusible",voltage_v:"Tensión (V)",coil_v:"Bobina (V)",coil_type:"Tipo de bobina",utilization_category:"Categoría de utilización",tray_material:"Material bandeja",tray_type:"Tipo bandeja",socket_type:"Tipo base",socket_a:"Intensidad base (A)",data_kind:"Tipo de conexión",data_category:"Categoría de datos",data_shield:"Apantallamiento",earth_kind:"Tipo de tierra",earth_section_mm2:"Sección (mm²)"};
 const tasks=["Fabricante y referencia","Características técnicas","Unidad comercial","Alcance de suministro","Condiciones y cantidad","Procedencia documental","Restricciones","Comparabilidad"];
 const catalog=Object.freeze(definitions.map(([family,id,label,parameter,values])=>Object.freeze({family,id,label,parameter,values:Object.freeze(values.map(v=>String(v)))})));
 const fixtures=Object.freeze(catalog.flatMap(c=>c.values.flatMap((parameter,i)=>["compra","oferta"].map((source,j)=>Object.freeze({
 id:`demo-${c.id}-${i}-${j}`,subcategory:c.id,parameter,source,brand:j?"Marca de prueba B":"Marca de prueba A",unit:c.family==="cables"||c.family==="canalizaciones"||c.family==="puesta_tierra"?"m":"ud",date:"2026-12-10",validUntil:j?"2026-12-31":null,minimum:1,maximum:j?20:100,
 state:i%2?"incompleto":"perfil_minimo_completo",document:"Documento sintético (no comercial)",locator:`Ejemplo ${i+1}`,estimateReady:false
 })))));
 const byId=id=>catalog.find(c=>c.id===id);
 function filterDemo(filter){
  if(!filter||!byId(filter.subcategory)||!["all","compra","oferta"].includes(filter.source))return [];
  const qty=Number(filter.quantity);
  const asOf=filter.date;
  if(!Number.isFinite(qty)||qty<=0||typeof asOf!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(asOf))return [];
  const d=new Date(asOf+"T00:00:00Z");
  if(!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==asOf)return [];
  return fixtures.filter(r=>r.subcategory===filter.subcategory&&(!filter.parameter||r.parameter===filter.parameter)
   &&(filter.source==="all"||r.source===filter.source)&&(!filter.brand||r.brand===filter.brand)&&(!filter.unit||r.unit===filter.unit)
   &&r.date<=asOf&&(!r.validUntil||r.validUntil>=asOf)&&qty>=r.minimum&&qty<=r.maximum);
 }
 function statusFor(rows){return {purchase:rows.filter(r=>r.source==="compra").length,offer:rows.filter(r=>r.source==="oferta").length,estimateReady:false,net:null,raee:null};}
 return {catalog,families,labels,tasks,byId,filterDemo,statusFor};
}
export const previewModel=createCatalogPreview();
export function initBudgetCatalog({container,canOpen,fieldsFor}){
 const m=previewModel;
 let mounted=false;
 const q=id=>container.querySelector("#"+id);
 function close(){container.classList.add("hidden");container.replaceChildren();mounted=false;}
 function open(){
  if(!canOpen()){close();return false;}
  container.classList.remove("hidden");
  if(mounted)return true;
  mounted=true;
  container.innerHTML=`
<header class="lga-head catalog-head"><div><span class="lga-kicker">OFICINA TÉCNICA · HERRAMIENTAS</span><h2>Catálogo para presupuestar</h2><p>Material por características técnicas · compras y ofertas separadas</p></div><span class="lga-private">Vista previa · Sergio</span></header>
<div class="catalog-notice" role="note"><strong>Demostración sin datos comerciales</strong><span>Ejemplos sintéticos para probar la navegación. No se consultan ni guardan precios o revisiones reales.</span></div>
<div class="catalog-layout">
 <aside class="catalog-panel"><h3>Familias</h3><nav id="catFamilies" aria-label="Familias de material"></nav></aside>
 <div class="catalog-main">
 <section class="catalog-panel" aria-labelledby="catFilterTitle"><h3 id="catFilterTitle">Buscar material</h3>
 <div class="catalog-fields">
 <label for="catSub">Material<select id="catSub"></select></label>
 <label for="catParam"><span id="catParamLabel">Parámetro</span><select id="catParam"></select></label>
 <label for="catBrand">Fabricante<select id="catBrand"><option value="">Todos</option><option>Marca de prueba A</option><option>Marca de prueba B</option></select></label>
 <label for="catUnit">Unidad<select id="catUnit"><option value="">Todas</option><option value="ud">Unidad (ud)</option><option value="m">Metro (m)</option><option value="kg">Kilogramo (kg)</option></select></label>
 <label for="catQty">Cantidad<input id="catQty" type="number" min="0.001" step="any" value="10"></label>
 <label for="catDate">Fecha de consulta<input id="catDate" type="date" value="2026-12-14"></label>
 <label for="catSource">Origen<select id="catSource"><option value="all">Compras y ofertas</option><option value="compra">Compras PROSOEL</option><option value="oferta">Ofertas comerciales</option></select></label>
 </div><details class="catalog-details"><summary>Características para una estimación comparable</summary><ul id="catRequired"></ul><p>Los parámetros son orientativos para buscar. La estimación requiere verificar todos los atributos obligatorios y las condiciones.</p></details>
 </section>
 <div class="catalog-summary" aria-live="polite">
 <section class="catalog-panel"><span class="catalog-muted">Compras PROSOEL</span><strong id="catBuyCount">0 ejemplos</strong><span>Precio mínimo · mediana · máximo</span><b>— €</b><small>RAEE: sin evidencia</small></section>
 <section class="catalog-panel"><span class="catalog-muted">Ofertas comerciales</span><strong id="catOfferCount">0 ejemplos</strong><span>Precio mínimo · mediana · máximo</span><b>— €</b><small>RAEE: sin evidencia</small></section>
 </div>
 <section class="catalog-panel" aria-labelledby="catResultTitle"><div class="catalog-section-head"><h3 id="catResultTitle">Candidatos de demostración</h3><span id="catCount" role="status"></span></div><div class="catalog-table-wrap"><table class="catalog-table"><thead><tr><th scope="col">Material</th><th scope="col">Parámetro</th><th scope="col">Origen</th><th scope="col">Estado</th><th scope="col">Acción</th></tr></thead><tbody id="catRows"></tbody></table></div><p id="catEmpty" class="catalog-muted hidden">No hay ejemplos que coincidan. No se extrapolan valores.</p></section>
 <section id="catReview" class="catalog-panel hidden" aria-labelledby="catReviewTitle"><div class="catalog-section-head"><h3 id="catReviewTitle">Revisión asistida</h3><button type="button" class="secondary-button" id="catReviewClose">Cerrar</button></div><p id="catReviewItem"></p><p id="catTrace" class="catalog-muted"></p><div id="catChecklist"></div><p id="catReviewProgress" role="status"></p><button type="button" class="secondary-button" disabled>Guardar revisión (pendiente de integración)</button></section>
 </div>
</div>`;
  const el=(name,value)=>{const n=document.createElement(name);if(value!==undefined)n.textContent=String(value);return n;};
  const options=(select,items,selected)=>{select.replaceChildren();for(const [v,label] of items){const o=el("option",label);o.value=v;select.append(o);}if(items.some(([v])=>v===selected))select.value=selected;};
  let family="iluminacion",selectedRow=null;
  function resetReview(){selectedRow=null;q("catReview").classList.add("hidden");q("catChecklist").replaceChildren();q("catReviewItem").textContent="";q("catTrace").textContent="";q("catReviewProgress").textContent="";}
  function renderFamilies(){
   const nav=q("catFamilies");nav.replaceChildren();
   for(const [id,label] of Object.entries(m.families)){const b=el("button",label);b.type="button";b.className="catalog-family";b.setAttribute("aria-pressed",String(id===family));b.addEventListener("click",()=>{if(!canOpen()){close();return;}family=id;renderFamilies();renderSubcategories();});nav.append(b);}
  }
  function renderSubcategories(){options(q("catSub"),m.catalog.filter(c=>c.family===family).map(c=>[c.id,c.label]));renderParameters();}
  function renderParameters(){
   const c=m.byId(q("catSub").value);if(!c)return;
   q("catParamLabel").textContent=c.parameter;
   options(q("catParam"),[["","Todos"],...c.values.map(v=>[v,v])]);
   q("catRequired").replaceChildren(...(typeof fieldsFor==="function"?fieldsFor(c.id)||[]:[]).map(k=>el("li",m.labels[k]||k)));
   renderRows();
  }
  function openReview(r){
   if(!canOpen()){close();return;}
   resetReview();selectedRow=r.id;q("catReview").classList.remove("hidden");
   q("catReviewItem").textContent=m.byId(r.subcategory).label+" · "+r.parameter+" · "+r.brand;
   q("catTrace").textContent=r.document+" · "+r.locator+" · "+r.date+" · unidad "+r.unit;
   const checkboxes=[];
   const update=()=>{q("catReviewProgress").textContent=checkboxes.filter(c=>c.checked).length+"/"+m.tasks.length+" comprobaciones de ejemplo. No se guarda ni se aprueba ningún material.";};
   for(const task of m.tasks){const label=el("label");label.className="catalog-check";const cb=el("input");cb.type="checkbox";cb.addEventListener("change",update);checkboxes.push(cb);label.append(cb,el("span",task));q("catChecklist").append(label);}
   update();q("catReviewClose").focus();
  }
  function renderRows(){
   if(!canOpen()){close();return;}
   resetReview();
   const filters={subcategory:q("catSub").value,parameter:q("catParam").value,brand:q("catBrand").value,unit:q("catUnit").value,quantity:q("catQty").value,date:q("catDate").value,source:q("catSource").value};
   const rows=m.filterDemo(filters),s=m.statusFor(rows);
   q("catBuyCount").textContent=s.purchase+" ejemplos";q("catOfferCount").textContent=s.offer+" ejemplos";q("catCount").textContent=rows.length+" ejemplos";
   const body=q("catRows");body.replaceChildren();
   q("catEmpty").classList.toggle("hidden",rows.length>0);
   for(const r of rows){
    const tr=el("tr");
    for(const text of [m.byId(r.subcategory).label+" · "+r.brand,r.parameter,r.source==="compra"?"Compra":"Oferta",r.state==="incompleto"?"Incompleto":"Perfil mínimo"])tr.append(el("td",text));
    const td=el("td"),b=el("button","Revisar ejemplo");b.type="button";b.className="secondary-button";b.addEventListener("click",()=>openReview(r));td.append(b);tr.append(td);body.append(tr);
   }
  }
  q("catSub").addEventListener("change",renderParameters);
  for(const id of ["catParam","catBrand","catUnit","catQty","catDate","catSource"])q(id).addEventListener("input",renderRows);
  q("catReviewClose").addEventListener("click",()=>{resetReview();q("catSub").focus();});
  renderFamilies();renderSubcategories();return true;
 }
 return {open,close};
}
