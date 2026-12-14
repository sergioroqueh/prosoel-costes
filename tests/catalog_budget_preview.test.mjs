import {previewModel} from '../app/static/catalog_budget_preview.mjs';
function previewChecks(api){
 const q={subcategory:"downlight",parameter:"5",source:"all",brand:"",unit:"ud",quantity:"10",date:"2026-12-14"};
 const f=over=>api.filterDemo({...q,...over}),check=(name,fn)=>{if(!fn())throw Error("FAIL "+name);return name};
 return [
 check("18 subcategories",()=>api.catalog.length===18),
 check("source separation",()=>f({source:"compra"}).length===1&&f({source:"oferta"}).length===1),
 check("two synthetic rows",()=>f({}).length===2),
 check("exact power",()=>f({parameter:"50"}).length===0),
 check("brand filter",()=>f({brand:"Marca de prueba A"}).length===1),
 check("unit filter",()=>f({unit:"m"}).length===0),
 check("quantity boundary",()=>f({quantity:"20"}).length===2&&f({quantity:"21"}).length===1),
 check("expired offer excluded",()=>f({date:"2027-01-01"}).length===1),
 check("future excluded",()=>f({date:"2026-12-09"}).length===0),
 check("invalid quantity rejected",()=>f({quantity:"0"}).length===0),
 check("invalid calendar date rejected",()=>f({date:"2026-02-31"}).length===0),
 check("unknown subcategory rejected",()=>f({subcategory:"other"}).length===0),
 check("source invalid rejected",()=>f({source:"other"}).length===0),
 check("no price or approval",()=>{const r=api.statusFor(f({}));return !r.estimateReady&&r.net===null&&r.raee===null&&r.purchase===1&&r.offer===1&&f({}).every(x=>!x.estimateReady&&!Object.hasOwn(x,"net"))}),
 check("review task list",()=>api.tasks.length===8),
 check("category typed string exact",()=>f({subcategory:"energia",parameter:"3G2.5",unit:"m"}).length===2&&f({subcategory:"energia",parameter:"3X2.5",unit:"m"}).length===2)
 ];
}
const checks=previewChecks(previewModel);console.log(`${checks.length}/${checks.length} PASS`);
