import * as api from '../app/static/catalog_review_queue.mjs';
function runQueueChecks(api){
 const row=(over={})=>({source:"compra",id:"1",subcategory:"downlight",profileState:"perfil_minimo_completo",browseValue:5,...over});
 const check=(name,fn)=>{if(!fn())throw Error("FAIL "+name);return name};
 const throws=fn=>{try{fn();return false}catch{return true}};
 const q=(rows,opts)=>api.buildReviewQueue(rows,opts);
 return [
 check("prioritize complete profiles",()=>q([row()]).counts.first===1),
 check("partial browse prioritized",()=>q([row({profileState:"incompleto"})]).counts.complete===1),
 check("partial with no browse stays backlog",()=>q([row({profileState:"incompleto",browseValue:null})]).counts.backlog===1),
 check("conflict routed separately",()=>q([row({profileState:"conflicto"})]).counts.conflict===1),
 check("restriction overrides priority",()=>q([row({restricted:true})]).counts.excluded===1),
 check("excluded material has no approval tasks",()=>q([row({profileState:"excluido"})]).groups.excluded[0].tasks.length===0),
 check("same id across sources separate",()=>q([row(),row({source:"oferta"})]).counts.first===2),
 check("duplicate same source refused",()=>throws(()=>q([row(),row()]))),
 check("unknown state refused",()=>throws(()=>q([row({profileState:"invented"})]))),
 check("family filter",()=>q([row(),row({id:"2",subcategory:"fusible"})],{subcategory:"fusible"}).counts.first===1),
 check("all review gates explicit",()=>{const t=q([row()]).groups.first[0].tasks;return t.includes("confirm_manufacturer_reference")&&t.includes("confirm_price_unit")&&t.includes("check_restrictions")&&t.includes("review_comparison_profile")}),
 check("queue cannot approve even if every flag true",()=>{const r=q([row({identityConfirmed:true,technicalReviewed:true,unitReviewed:true,scopeReviewed:true,commercialReviewed:true,provenanceReviewed:true,restricted:false,comparabilityReviewed:true})]);return !r.estimateReady&&!r.groups.first[0].estimateReady&&r.groups.first[0].tasks.length===0}),
 check("no prices included",()=>!JSON.stringify(q([row({net:12345,price:12345})])).includes("12345")),
 check("group by source and subcategory",()=>q([row(),row({source:"oferta"}),row({id:"2",subcategory:"fusible"})]).bySubcategory.length===3)
 ];
}
const checks=runQueueChecks(api);console.log(`${checks.length}/${checks.length} PASS`);
