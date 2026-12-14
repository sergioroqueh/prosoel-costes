// R06D: documentary review input and advanced query validation. No price approval.
import {fieldsFor} from "./catalog_price_estimator.mjs";
const numbers=new Set(["power_w","lumens","cct_k","autonomy_h","current_a","breaking_ka","sensitivity_ma","diameter_mm","resistance_n","voltage_v","coil_v","socket_a","earth_section_mm2"]);
export const units=Object.freeze(["ud","m","kg","rollo 5 m","perfil 2 m"]);
export const confirmations=Object.freeze(["technical","unit","commercial","comparability"]);
const obj=v=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const trim=(v,max=200)=>typeof v==="string"?v.trim().normalize("NFC").slice(0,max+1):"";
const validText=(v,max=200)=>{const s=trim(v,max);return s.length>0&&s.length<=max;};
const positive=v=>typeof v==="number"&&Number.isFinite(v)&&v>0;
const date=v=>{if(typeof v!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(v))return false;const d=new Date(v+"T00:00:00Z");return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;};
export const numericField=k=>numbers.has(k);
export function parseAttribute(k,raw){
 if(numbers.has(k)){
  if(typeof raw==="number")return positive(raw)?raw:null;
  if(typeof raw!=="string"||!/^\d+(?:[.,]\d+)?$/.test(raw.trim()))return null;
  const n=Number(raw.trim().replace(",","."));return positive(n)?n:null;
 }
 return validText(raw)?trim(raw):null;
}
function evidenceRef(raw){
 return obj(raw)&&validText(raw.document,500)&&validText(raw.locator,500)?{document:trim(raw.document,500),locator:trim(raw.locator,500)}:null;
}
export function buildReviewEvidence(input,{decision="draft",observation}={}){
 if(!obj(input)||!["draft","reviewed","rejected","conflict"].includes(decision))throw Error("Revisión inválida.");
 const fields=fieldsFor(input.subcategory);if(!fields)throw Error("Subcategoría inválida.");
 const issues=[], evidence={subcategory:input.subcategory,attributes:{},attributeEvidence:{},confirmations:{}};
 const put=(key,max=200)=>{if(validText(input[key],max))evidence[key]=trim(input[key],max);else if(trim(input[key],max))issues.push(key+" inválido");};
 put("manufacturer");put("manufacturerReference");put("notes",4000);
 if(units.includes(input.unit))evidence.unit=input.unit;
 if(["supply_only","installed","unknown"].includes(input.scope))evidence.scope=input.scope;
 if(["unrestricted","restricted","unknown"].includes(input.restriction))evidence.restriction=input.restriction;
 if(["net_ex_vat_ex_raee","unknown"].includes(input.priceBasis))evidence.priceBasis=input.priceBasis;
 for(const k of fields){
  const r=input.fields?.[k];
  if(!obj(r))continue;
  const v=parseAttribute(k,r.value),ref=evidenceRef(r);
  if(v!==null){evidence.attributes[k]=v;if(ref)evidence.attributeEvidence[k]={value:v,...ref};}
  else if(trim(String(r.value??"")))issues.push(k+" inválido");
 }
 for(const k of ["identityEvidence","commercialEvidence"]){const ref=evidenceRef(input[k]);if(ref)evidence[k]=ref;}
 for(const k of confirmations)evidence.confirmations[k]=input.confirmations?.[k]===true;
 const rule=input.quantityRule;
 if(obj(rule)&&["unrestricted","exact","range"].includes(rule.kind)&&validText(rule.evidence,1000)){
  const r={kind:rule.kind,evidence:trim(rule.evidence,1000)};
  if(rule.kind==="exact"&&positive(parseAttribute("current_a",rule.exact)))r.exact=parseAttribute("current_a",rule.exact);
  if(rule.kind==="range"){const min=parseAttribute("current_a",rule.min),max=parseAttribute("current_a",rule.max);if(positive(min)&&positive(max)&&max>=min){r.min=min;r.max=max;}}
  if(r.kind==="unrestricted"||r.exact!==undefined||r.min!==undefined)evidence.quantityRule=r;
 }
 if(["rejected","conflict"].includes(decision)&&!evidence.notes)issues.push("Indica el motivo de la decisión.");
 if(decision==="reviewed"){
  if(observation?.source_eligible!==true||!date(observation?.observation_date))issues.push("Observación bloqueada o sin fecha.");
  if(!evidence.manufacturer||!evidence.manufacturerReference||!evidence.identityEvidence)issues.push("Identidad del fabricante sin documentar.");
  if(!evidence.unit||observation?.source==="offer"&&evidence.unit!==observation.fact?.unit)issues.push("Unidad comercial no confirmada.");
  if(evidence.scope!=="supply_only"||evidence.restriction!=="unrestricted"||evidence.priceBasis!=="net_ex_vat_ex_raee")issues.push("Alcance, restricciones o base de precio no confirmados.");
  if(!evidence.commercialEvidence||!evidence.quantityRule)issues.push("Condiciones comerciales sin documentar.");
  for(const k of fields)if(!Object.hasOwn(evidence.attributes,k)||!Object.hasOwn(evidence.attributeEvidence,k))issues.push("Falta evidencia: "+k);
  if(confirmations.some(k=>!evidence.confirmations[k]))issues.push("Faltan confirmaciones explícitas.");
 }
 // Never emit source price, approval, reviewer or an estimate flag inside evidence.
 return {ok:issues.length===0,issues,evidence,estimateReady:false};
}
export function buildAdvancedQuery(subcategory,input){
 const fields=fieldsFor(subcategory);
 if(!fields||!obj(input))throw Error("Filtro inválido.");
 const result={brand:null,unit:null,quantity:null,asOf:null,ageDays:null,attributes:{}};
 if(input.brand){if(!validText(input.brand))throw Error("Fabricante inválido.");result.brand=trim(input.brand);}
 if(input.unit){if(!units.includes(input.unit))throw Error("Unidad inválida.");result.unit=input.unit;}
 if(input.quantity!==""&&input.quantity!=null){const n=parseAttribute("current_a",input.quantity);if(!positive(n))throw Error("Cantidad inválida.");result.quantity=n;}
 if(input.asOf){if(!date(input.asOf))throw Error("Fecha inválida.");result.asOf=input.asOf;}
 if(input.ageDays!==""&&input.ageDays!=null){const n=parseAttribute("current_a",input.ageDays);if(!Number.isInteger(n)||n<1||n>3650)throw Error("Antigüedad: entre 1 y 3650 días.");result.ageDays=n;}
 for(const [k,v] of Object.entries(input.attributes??{})){if(!fields.includes(k))throw Error("Atributo desconocido.");if(v===""||v==null)continue;const p=parseAttribute(k,v);if(p===null)throw Error("Valor inválido: "+k);result.attributes[k]=p;}
 if(!result.asOf)throw Error("Indica una fecha de consulta.");
 return result;
}
