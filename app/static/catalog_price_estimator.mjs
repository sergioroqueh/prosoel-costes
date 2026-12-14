// R05A: pure preview estimator. Only synthetic tests; authorization/reviews must be verified upstream.
function createEstimator(){
 const VERSION="R05A-v1";
 // Minimum fields for a reviewed comparison profile, not a substitution approval.
 const profiles={
  downlight:["power_w","lumens","cct_k","ip","mounting"],
  panel:["power_w","lumens","cct_k","ip","mounting","dimensions_token"],
  pantalla_estanca:["power_w","lumens","cct_k","ip","mounting"],
  campana:["power_w","lumens","cct_k","ip"],
  proyector:["power_w","lumens","cct_k","ip"],
  emergencia:["lumens","autonomy_h","ip","mounting"],
  magnetotermico:["poles","current_a","curve","breaking_ka","breaking_standard"],
  diferencial:["poles","current_a","sensitivity_ma","rcd_type"],
  combinado:["poles","current_a","curve","breaking_ka","breaking_standard","sensitivity_ma","rcd_type"],
  energia:["cable_type","conductors_section","cable_grade","conductor_material","cpr_class"],
  tubo_corrugado:["diameter_mm","resistance_n","material"],
  tubo_rigido:["diameter_mm","resistance_n","material"],
  fusible:["current_a","fuse_class","fuse_size","voltage_v"],
  contactor:["poles","current_a","coil_v","coil_type","utilization_category"],
  bandeja:["dimensions_token","tray_material","tray_type"],
  enchufe:["socket_type","socket_a","voltage_v","mounting"],
  conectividad:["data_kind","data_category","data_shield"],
  tierra:["earth_kind","earth_section_mm2"]
 };
 const numericFields=new Set(["power_w","lumens","cct_k","autonomy_h","current_a","breaking_ka","sensitivity_ma","diameter_mm","resistance_n","voltage_v","coil_v","socket_a","earth_section_mm2"]);
 const str=x=>typeof x==="string"&&x.trim().length>0;
 const canonical=x=>str(x)?x.trim().normalize("NFC").toUpperCase():null;
 const pos=x=>typeof x==="number"&&Number.isFinite(x)&&x>0;
 const nonneg=x=>typeof x==="number"&&Number.isFinite(x)&&x>=0;
 const date=x=>{
  if(typeof x!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(x))return false;
  const t=new Date(x+"T00:00:00Z");
  return Number.isFinite(t.getTime())&&t.toISOString().slice(0,10)===x;
 };
 const unit=x=>["ud","m","kg","rollo 5 m","perfil 2 m"].includes(x);
 const idKey=(...x)=>JSON.stringify(x);
 const object=x=>x!==null&&typeof x==="object"&&!Array.isArray(x);
 const attrValue=(k,v)=>numericFields.has(k)?(pos(v)?v:null):str(v)?canonical(v):null;
 const same=(a,b)=>a===b;
 const fieldsFor=sub=>Object.prototype.hasOwnProperty.call(profiles,sub)?[...profiles[sub]]:null;
 function validateQuery(q){
  if(!object(q)||!fieldsFor(q.subcategory)||!date(q.asOf)||!unit(q.unit)||!pos(q.quantity)||!Number.isInteger(q.purchaseMaxAgeDays)||q.purchaseMaxAgeDays<1||q.purchaseMaxAgeDays>3650||!object(q.attributes))throw Error("Consulta incompleta");
  if(q.brand!==undefined&&q.brand!==null&&!str(q.brand))throw Error("Marca no válida");
  const required=fieldsFor(q.subcategory);
  const fields=[...new Set([...required,...Object.keys(q.attributes)])].sort();
  if(fields.some(k=>!Object.prototype.hasOwnProperty.call(q.attributes,k)||attrValue(k,q.attributes[k])===null))throw Error("Faltan atributos explícitos para estimar");
  return {subcategory:q.subcategory,asOf:q.asOf,unit:q.unit,quantity:q.quantity,purchaseMaxAgeDays:q.purchaseMaxAgeDays,brand:canonical(q.brand),fields,attributes:Object.fromEntries(fields.map(k=>[k,attrValue(k,q.attributes[k])]))};
 }
 function reviewIssues(row){
  const issues=[];
  if(!object(row))return ["invalid_observation"];
  if(!["purchase","offer"].includes(row.source))issues.push("source_not_material");
  if(row.scope!=="supply_only")issues.push("scope_not_supply");
  if(row.restricted!==false)issues.push("restriction_unknown_or_active");
  if(row.sourceEligible!==true)issues.push("source_not_eligible");
  if(row.identityConfirmed!==true||!str(row.manufacturer)||!str(row.manufacturerReference))issues.push("identity_unconfirmed");
  if(!str(row.commercialIdentity)||!str(row.observationId)||!str(row.revision)||!str(row.supplier))issues.push("missing_identity_or_revision");
  if(!str(row.provenance?.document)||!str(row.provenance?.locator))issues.push("missing_provenance");
  if(row.profileState==="conflict"||row.profileState==="excluded")issues.push("technical_conflict");
  const review=row.review;
  // This is a data contract; authorization and review integrity must be enforced server-side.
  if(!object(review)||review.status!=="approved"||review.observationId!==row.observationId||review.revision!==row.revision||!str(review.reviewedBy)||!date(review.reviewedOn)||review.technical!==true||review.unit!==true||review.commercial!==true||review.comparability!==true)issues.push("review_missing_or_stale");
  if(!unit(row.unit))issues.push("unit_unconfirmed");
  if(row.currency!=="EUR"||row.priceBasis!=="net_ex_vat_ex_raee"||!pos(row.net))issues.push("price_basis_invalid");
  if(row.raee!==null&&!nonneg(row.raee))issues.push("raee_invalid");
  if(!date(row.date))issues.push("date_invalid");
  const p=fieldsFor(row.subcategory);
  if(!p||!object(row.attributes)||p.some(k=>!Object.prototype.hasOwnProperty.call(row.attributes,k)||attrValue(k,row.attributes[k])===null))issues.push("technical_fields_missing");
  if(row.attributes&&p){
   for(const k of Object.keys(row.attributes)){
    const evidence=row.attributeEvidence?.[k];
    if(attrValue(k,row.attributes[k])===null||!object(evidence)||evidence.reviewed!==true||!str(evidence.document)||!str(evidence.locator)||!same(attrValue(k,evidence.value),attrValue(k,row.attributes[k]))) {issues.push("attribute_evidence_missing_or_mismatch");break;}
   }
  }
  const term=row.quantityRule;
  if(!object(term)||term.confirmed!==true||!["unrestricted","range","exact"].includes(term.kind)||!str(term.evidence))issues.push("quantity_rule_unconfirmed");
  else if(term.kind==="exact"&&!pos(term.exact))issues.push("quantity_rule_invalid");
  else if(term.kind==="range"&&(!pos(term.min)||!pos(term.max)||term.min>term.max))issues.push("quantity_rule_invalid");
  if(row.source==="offer"&&(!date(row.validUntil)||!date(row.date)||row.validUntil<row.date))issues.push("offer_validity_unknown");
  return issues;
 }
 function quantityMatches(term,qty){
  if(term.kind==="unrestricted")return true;
  if(term.kind==="exact")return qty===term.exact;
  return qty>=term.min&&qty<=term.max;
 }
 function fingerprint(row){
  // Stable comparison of all business-relevant reviewed values; duplicates are only exact facts.
  const sorted=x=>object(x)?Object.fromEntries(Object.keys(x).sort().map(k=>[k,sorted(x[k])])):Array.isArray(x)?x.map(sorted):x;
  return JSON.stringify(sorted({source:row.source,commercialIdentity:row.commercialIdentity,supplier:row.supplier,manufacturer:canonical(row.manufacturer),reference:canonical(row.manufacturerReference),subcategory:row.subcategory,date:row.date,validUntil:row.validUntil,unit:row.unit,net:row.net,raee:row.raee,attributes:row.attributes,quantityRule:row.quantityRule,scope:row.scope,restricted:row.restricted,priceBasis:row.priceBasis,currency:row.currency,identityConfirmed:row.identityConfirmed,sourceEligible:row.sourceEligible,profileState:row.profileState}));
 }
 function estimate(rows,query,options={}){
  const q=validateQuery(query);
  if(!Array.isArray(rows))throw Error("Observaciones inválidas");
  // Fail closed until a server-backed adapter certifies a complete, authorized observation set.
  // Never connect this option directly to a client checkbox or an untrusted request.
  if(options.completeAuthorizedSet!==true)return {version:VERSION,status:"hold_unverified_input",purchase:null,offer:null,excluded:{},estimateReady:false};
  const excluded={};
  const count=(reason,n=1)=>{excluded[reason]=(excluded[reason]??0)+n;};
  const groups=new Map();
  const blockedSources=new Set(),blockedIdentities=new Set();
  for(const row of rows){
   if(!object(row)||!["purchase","offer"].includes(row.source)){count("unsupported_source");continue;}
   // Input must include all variants of candidate commercial identities, even unreviewed newer rows.
   if(!str(row.commercialIdentity)){count("unorderable_observation");blockedSources.add(row.source);continue;}
   const key=idKey(row.source,row.commercialIdentity);
   if(!date(row.date)){count("unorderable_observation");blockedIdentities.add(key);continue;}
   if(row.date>q.asOf){count("future");continue;}
   if(!groups.has(key))groups.set(key,[]);
   groups.get(key).push(row);
  }
  const candidates=[];
  for(const [groupKey,group] of groups){
   const newest=group.reduce((v,r)=>r.date>v?r.date:v,"");
   const latest=group.filter(r=>r.date===newest);
   count("superseded",group.length-latest.length);
   if(blockedSources.has(group[0].source)){count("source_incomplete",latest.length);continue;}
   if(blockedIdentities.has(groupKey)){count("identity_incomplete",latest.length);continue;}
   // Do not select a cheaper or older row if a newer row is ineligible.
   const byFact=new Map();
   for(const row of latest){
    const key=fingerprint(row);
    if(!byFact.has(key))byFact.set(key,[]);
    byFact.get(key).push(row);
   }
   if(byFact.size!==1){count("same_day_commercial_conflict",latest.length);continue;}
   const duplicates=[...byFact.values()][0];
   const invalid=duplicates.flatMap(reviewIssues);
   if(invalid.length){for(const reason of new Set(invalid))count(reason);continue;}
   const r=duplicates[0];
   if(duplicates.some(x=>x.review.reviewedOn>q.asOf)){count("review_after_cutoff");continue;}
   if(r.subcategory!==q.subcategory||q.fields.some(k=>!same(attrValue(k,r.attributes[k]),q.attributes[k]))){count("technical_mismatch");continue;}
   if(q.brand&&canonical(r.manufacturer)!==q.brand){count("brand_mismatch");continue;}
   if(r.unit!==q.unit){count("unit_mismatch");continue;}
   if(r.source==="offer"&&r.validUntil<q.asOf){count("offer_expired");continue;}
   if(r.source==="purchase"&&(Date.parse(q.asOf)-Date.parse(r.date))/86400000>q.purchaseMaxAgeDays){count("purchase_stale");continue;}
   if(!quantityMatches(r.quantityRule,q.quantity)){count("quantity_mismatch");continue;}
   count("duplicate_fact",duplicates.length-1);
   candidates.push({row:r,trace:duplicates.map(x=>({observationId:x.observationId,revision:x.revision,supplier:x.supplier,date:x.date,document:x.provenance.document,locator:x.provenance.locator,reviewedOn:x.review.reviewedOn,net:x.net,raee:x.raee}))});
  }
  // One observation per verified manufacturer/reference and source; repeat purchases and suppliers
  // must not overweight one product. Same-day different commercial facts are held, not averaged.
  const products=new Map();
  for(const c of candidates){
   const r=c.row,key=idKey(r.source,canonical(r.manufacturer),canonical(r.manufacturerReference));
   if(!products.has(key))products.set(key,[]);
   products.get(key).push(c);
  }
  const accepted=[];
  for(const cs of products.values()){
   const newest=cs.reduce((v,c)=>c.row.date>v?c.row.date:v,"");
   const latest=cs.filter(c=>c.row.date===newest);
   count("repeat_product",cs.length-latest.length);
   if(new Set(latest.map(c=>idKey(c.row.net,c.row.raee))).size!==1){count("same_day_product_conflict",latest.length);continue;}
   const r=latest[0].row;
   accepted.push({source:r.source,brand:canonical(r.manufacturer),reference:canonical(r.manufacturerReference),date:r.date,net:r.net,raee:r.raee,trace:latest.flatMap(c=>c.trace)});
   count("repeat_product",latest.length-1);
  }
  const stats=values=>{
   if(!values.length)return null;
   const a=[...values].sort((a,b)=>a-b),mid=Math.floor(a.length/2);
   return {count:a.length,min:a[0],median:a.length%2?a[mid]:a[mid-1]/2+a[mid]/2,max:a.at(-1)};
  };
  const summary=items=>{
   const n=items.length;
   const known=items.filter(x=>x.raee!==null);
   return {status:n===0?"no_evidence":n===1?"single_price": "range",sample:n,net:stats(items.map(x=>x.net)),raee:stats(known.map(x=>x.raee)),raeeUnknown:n-known.length,netPlusRaee:n>0&&known.length===n?stats(items.map(x=>x.net+x.raee)):null,observations:items};
  };
  const sourceSummary=source=>{
   const items=accepted.filter(x=>x.source===source),brands=[...new Set(items.map(x=>x.brand))].sort();
   return {...summary(items),byBrand:brands.map(brand=>({brand,...summary(items.filter(x=>x.brand===brand))}))};
  };
  const purchase=sourceSummary("purchase"),offer=sourceSummary("offer");
  const result={version:VERSION,status:accepted.length?"evidence_available":"no_evidence",query:q,purchase,offer,excluded,estimateReady:false};
  // This calculation is a preview; it never grants production eligibility.
  return result;
 }
 return {VERSION,fieldsFor,reviewIssues,estimate};
}
const api=createEstimator();
export const {VERSION,fieldsFor,reviewIssues,estimate}=api;
