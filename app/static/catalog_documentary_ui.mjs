// R06D: accessible documentary editor and advanced search form. DOM text only.
import {units,confirmations,numericField} from "./catalog_documentary_review.mjs";
const make=(tag,text)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=String(text);return n;};
const str=x=>x==null?"":String(x);
function field(parent,id,label,initial="",opts=null){
 const wrap=make("label",label);wrap.htmlFor=id;
 const n=make(opts?"select":"input");n.id=id;
 if(opts){for(const [v,t] of opts){const o=make("option",t);o.value=v;n.append(o);}}
 else {n.type="text";n.maxLength=500;}
 n.value=str(initial);wrap.append(n);parent.append(wrap);return n;
}
const choices=(values)=>[["","Sin confirmar"],...values.map(v=>[v,v])];
const refFields=(parent,prefix,label,value)=>{const box=make("fieldset"),legend=make("legend",label);box.append(legend);parent.append(box);return {document:field(box,prefix+"Doc","Documento",value?.document),locator:field(box,prefix+"Loc","Página / fila / apartado",value?.locator)};};
const readRef=r=>({document:r.document.value,locator:r.locator.value});
export function mountDocumentaryEditor(parent,{detail,subcategory,fields,labels,suggestions={}}){
 const old=detail.state==="stale"||detail.latestEvent?.evidence?.subcategory!==subcategory?{}:detail.latestEvent?.evidence||{};
 const panel=make("details");panel.className="catalog-details catalog-doc-editor";
 panel.append(make("summary","Ficha técnica y comercial documentada"));
 panel.append(make("p","Introduce solo datos comprobados. Conserva fabricante y referencia tal como constan en el documento. Una revisión completa no autoriza la estimación."));
 if(detail.state==="stale")panel.append(make("p","La evidencia anterior está obsoleta; no se reutiliza automáticamente."));
 const grid=make("div");grid.className="catalog-fields";panel.append(grid);
 const manufacturer=field(grid,"docManufacturer","Fabricante confirmado",old.manufacturer);
 const manufacturerReference=field(grid,"docReference","Referencia de fabricante",old.manufacturerReference);
 const unit=field(grid,"docUnit","Unidad comercial",old.unit,choices(units));
 const scope=field(grid,"docScope","Alcance",old.scope,[["","Sin confirmar"],["supply_only","Solo suministro"],["installed","Suministro e instalación"],["unknown","Desconocido"]]);
 const restriction=field(grid,"docRestriction","Restricciones",old.restriction,[["","Sin confirmar"],["unrestricted","Sin restricciones verificadas"],["restricted","Uso restringido (p. ej. HERMAFER)"],["unknown","Desconocidas"]]);
 const basis=field(grid,"docBasis","Base del importe",old.priceBasis,[["","Sin confirmar"],["net_ex_vat_ex_raee","Neto, sin IVA ni RAEE"],["unknown","Desconocida"]]);
 const identity=refFields(panel,"docIdentity","Evidencia de identidad",old.identityEvidence);
 const commercial=refFields(panel,"docCommercial","Evidencia comercial, alcance y restricciones",old.commercialEvidence);
 const tech=make("fieldset");tech.append(make("legend","Características mínimas de la categoría"));panel.append(tech);
 const table=make("div");table.className="catalog-document-grid";tech.append(table);
 const controls={};
 for(const k of fields){
  const block=make("div");block.className="catalog-doc-field";block.append(make("strong",labels[k]||k));
  controls[k]={value:field(block,"doc-"+k,"Valor",old.attributes?.[k]),document:field(block,"doc-"+k+"-document","Documento",old.attributeEvidence?.[k]?.document),locator:field(block,"doc-"+k+"-locator","Localizador",old.attributeEvidence?.[k]?.locator)};
  if(numericField(k))controls[k].value.inputMode="decimal";
  table.append(block);
 }
 const suggested=Object.entries(suggestions).filter(([k,v])=>Object.hasOwn(controls,k)&&(typeof v==="string"||typeof v==="number"));
 if(suggested.length){
  const copy=make("button","Copiar sugerencias a campos vacíos");copy.type="button";copy.className="secondary-button";
  const hint=make("p","Sugerencias automáticas de descripciones: "+suggested.map(([k,v])=>(labels[k]||k)+": "+v).join(" · ")+". No son evidencia verificada.");
  copy.addEventListener("click",()=>{for(const [k,v] of suggested){const node=controls[k].value;if(!node.value){node.value=String(v);node.dispatchEvent(new Event("input",{bubbles:true}));}}});
  tech.append(hint,copy);
 }
 const quantity=make("fieldset");quantity.append(make("legend","Condiciones de cantidad"));panel.append(quantity);
 const kind=field(quantity,"docQuantityKind","Tipo de condición",old.quantityRule?.kind,[["","Sin confirmar"],["exact","Cantidad exacta"],["range","Intervalo documentado"],["unrestricted","Sin mínimo ni límite documentados"]]);
 const exact=field(quantity,"docQuantityExact","Cantidad exacta",old.quantityRule?.exact),min=field(quantity,"docQuantityMin","Cantidad mínima",old.quantityRule?.min),max=field(quantity,"docQuantityMax","Cantidad máxima",old.quantityRule?.max);
 const qtyEvidence=field(quantity,"docQuantityEvidence","Documento y localizador de la condición",old.quantityRule?.evidence);
 const visibility=()=>{exact.parentNode.classList.toggle("hidden",kind.value!=="exact");min.parentNode.classList.toggle("hidden",kind.value!=="range");max.parentNode.classList.toggle("hidden",kind.value!=="range");};
 kind.addEventListener("change",visibility);visibility();
 const checks=make("fieldset");checks.append(make("legend","Confirmaciones explícitas"));panel.append(checks);
 const titles={technical:"Características verificadas",unit:"Unidad y envase verificados",commercial:"Condiciones comerciales, alcance y restricciones verificados",comparability:"Comparabilidad técnica revisada para esta categoría"};
 const flags={};
 for(const k of confirmations){const label=make("label"),cb=make("input");cb.type="checkbox";cb.id="docConfirm-"+k;cb.checked=old.confirmations?.[k]===true;label.className="catalog-check";label.append(cb,make("span",titles[k]));checks.append(label);flags[k]=cb;}
 // A change in the documented inputs requires explicit re-confirmation.
 panel.addEventListener("input",e=>{if(!Object.values(flags).includes(e.target))for(const cb of Object.values(flags))cb.checked=false;});
 panel.addEventListener("change",e=>{if(!Object.values(flags).includes(e.target))for(const cb of Object.values(flags))cb.checked=false;});
 parent.append(panel);
 return {read:notes=>({subcategory,manufacturer:manufacturer.value,manufacturerReference:manufacturerReference.value,unit:unit.value,scope:scope.value,restriction:restriction.value,priceBasis:basis.value,identityEvidence:readRef(identity),commercialEvidence:readRef(commercial),fields:Object.fromEntries(Object.entries(controls).map(([k,r])=>[k,{value:r.value.value,document:r.document.value,locator:r.locator.value}])),quantityRule:{kind:kind.value,exact:exact.value,min:min.value,max:max.value,evidence:qtyEvidence.value},confirmations:Object.fromEntries(Object.entries(flags).map(([k,v])=>[k,v.checked])),notes})};
}
function madridDate(){const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Europe/Madrid",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());return ["year","month","day"].map(k=>parts.find(p=>p.type===k).value).join("-");}
export function mountAdvancedFilters(parent,{subcategory,fields,labels,onApply,onReset,onPreview,onChange}){
 parent.replaceChildren();
 const panel=make("details");panel.className="catalog-details";panel.append(make("summary","Filtros avanzados · evidencia revisada"));
 panel.append(make("p","Solo observaciones revisadas y vigentes, con evidencia de la última fecha. No incluye pendientes, versiones obsoletas ni precios aprobados."));
 const grid=make("div");grid.className="catalog-fields";panel.append(grid);
 const brand=field(grid,"advBrand","Fabricante exacto");
 const unit=field(grid,"advUnit","Unidad","",[["","Todas"],...units.map(u=>[u,u])]);
 const qty=field(grid,"advQty","Cantidad");qty.inputMode="decimal";
 const asOf=field(grid,"advAsOf","Fecha de consulta",madridDate());asOf.type="date";asOf.value=madridDate();asOf.max=madridDate();
 const age=field(grid,"advAge","Antigüedad máxima compras (días)");age.inputMode="numeric";
 const inputs={};
 for(const k of fields){const n=field(grid,"adv-"+k,labels[k]||k);if(numericField(k))n.inputMode="decimal";inputs[k]=n;}
 const apply=make("button","Buscar evidencia revisada");apply.type="button";apply.className="secondary-button";
 const reset=make("button","Volver a todos los candidatos");reset.type="button";reset.className="secondary-button";
 const read=()=>({brand:brand.value,unit:unit.value,quantity:qty.value,asOf:asOf.value,ageDays:age.value,attributes:Object.fromEntries(Object.entries(inputs).map(([k,v])=>[k,v.value]))});
 apply.addEventListener("click",()=>onApply(read()));
 reset.addEventListener("click",onReset);
 panel.append(apply,reset);
 if(typeof onPreview==="function"){
  const preview=make("button","Consultar rangos de referencia (piloto)");preview.type="button";preview.id="advRangePreview";preview.className="secondary-button";
  preview.addEventListener("click",()=>onPreview(read()));
  panel.append(preview,make("p","El rango compara el perfil completo en ambas fuentes, sin depender de las páginas ni del selector de origen. Solo fecha actual y cuando el servidor lo autorice."));
 }
 if(typeof onChange==="function"){panel.addEventListener("input",onChange);panel.addEventListener("change",onChange);}
 parent.append(panel);
}
