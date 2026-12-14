import * as api from '../app/static/catalog_review_adapter.mjs';
import {estimate} from '../app/static/catalog_price_estimator.mjs';
function runAdapterChecks(api){
 const row=(over={})=>({source:"purchase",observation_id:"1",commercial_identity:"commercial:1",observation_date:"2026-12-10",source_eligible:true,fact_revision:"a".repeat(64),identity_revision:"b".repeat(64),fact:{net:10,supplier:"SYNTHETIC",source_file:"synthetic.xlsx",source_row:5},...over});
 const event=(o,over={})=>({id:"1",source:o.source,observation_id:o.observation_id,fact_revision:o.fact_revision,identity_revision:o.identity_revision,profile_version:"R05A-v1",decision:"reviewed",evidence:{manufacturer:"TEST",manufacturerReference:"0001",subcategory:"downlight",attributes:{power_w:5},attributeEvidence:{power_w:{value:5,document:"synthetic",locator:"1",reviewed:true}},unit:"ud",scope:"supply_only",restriction:"unrestricted",priceBasis:"net_ex_vat_ex_raee",quantityRule:{kind:"exact",exact:20,confirmed:true}},reviewer_id:"synthetic",reviewed_at:"2026-12-13T23:30:00Z",...over});
 const wrap=(o=row(),e=null)=>({observation:o,latestEvent:e});
 const a=entries=>api.adaptSnapshot(entries);
 const one=(o=row(),e=null)=>a([wrap(o,e)]).rows[0];
 const offer=()=>row({source:"offer",commercial_identity:"offer:1",fact:{net:20,raee:0.2,provider:"SYNTHETIC",unit:"ud",valid_until:"2027-01-01",provenance:[{file:"synthetic.pdf",sheet:"Histórico",row:5}]}});
 const check=(name,fn)=>{if(!fn())throw Error("FAIL "+name);return name};
 const throws=fn=>{try{fn();return false}catch{return true}};
 return [
 check("pending raw row retained",()=>one().net===10&&one().reviewState==="pending"&&!one().estimateReady),
 check("reviewed event still not approved",()=>{const o=row(),r=one(o,event(o));return r.reviewState==="reviewed"&&r.review.status==="reviewed"&&!r.identityConfirmed&&!r.attributeEvidence.power_w.reviewed&&!r.quantityRule.confirmed}),
 check("fact revision mismatch stale",()=>{const o=row();return one(o,event(o,{fact_revision:"c".repeat(64)})).reviewState==="stale"}),
 check("identity revision mismatch stale",()=>{const o=row();return one(o,event(o,{identity_revision:"c".repeat(64)})).reviewState==="stale"}),
 check("profile version mismatch stale",()=>{const o=row();return one(o,event(o,{profile_version:"old"})).reviewState==="stale"}),
 check("different observation event refused",()=>{const o=row();return throws(()=>one(o,event(o,{observation_id:"2"})))}),
 check("duplicate observation refused",()=>throws(()=>a([wrap(),wrap()]))),
 check("same numeric id different sources allowed",()=>a([wrap(),wrap(offer())]).rows.length===2),
 check("divergent identity versions refused",()=>throws(()=>a([wrap(),wrap(row({observation_id:"2",identity_revision:"c".repeat(64)}))]))),
 check("source blockers and missing dates retained",()=>{const r=a([wrap(row({source_eligible:false})),wrap(row({observation_id:"2",observation_date:null}))]);return r.rows.length===2&&r.summary.sourceBlocked===2}),
 check("review cannot supply a different net or RAEE",()=>{const o=row(),e=event(o);e.evidence.net=1;e.evidence.raee=9;const r=one(o,e);return r.net===10&&r.raee===null}),
 check("offer values and original provenance retained",()=>{const o=offer(),r=one(o,event(o));return r.net===20&&r.raee===0.2&&r.sourceProvenance.length===1&&r.unit==="ud"}),
 check("reviewed offer unit mismatch blocked",()=>{const o=offer(),e=event(o);e.evidence.unit="m";const r=one(o,e);return r.unit===null&&r.sourceBlocked}),
 check("review date uses Madrid",()=>{const o=row();return one(o,event(o)).review.reviewedOn==="2026-12-14"}),
 check("unknown RAEE not replaced with zero",()=>one().raee===null),
 check("no complete-authorized-set assertion can unlock preview",()=>{let options=null;const r=api.previewEstimate([{...wrap(),completeAuthorizedSet:true}],{},(rows,q,opt)=>{options=opt;return {status:"hold_unverified_input"}});return options.completeAuthorizedSet===false&&!r.estimateReady&&r.result.status==="hold_unverified_input"}),
 check("no synthetic approval event accepted",()=>{const o=row();return throws(()=>one(o,event(o,{decision:"approved"})))}),
 check("newer unreviewed row retained beside older reviewed",()=>{const o=row(),r=a([wrap(o,event(o)),wrap(row({observation_id:"2",observation_date:"2026-12-11"}))]);return r.rows.length===2&&r.summary.reviewed===1&&r.summary.pending===1})
 ];
}
const checks=runAdapterChecks(api);
const q={subcategory:'downlight',attributes:{power_w:5,lumens:450,cct_k:4000,ip:'44',mounting:'EMPOTRADO'},asOf:'2026-12-14',quantity:20,unit:'ud',purchaseMaxAgeDays:365};
if(api.previewEstimate([],q,estimate).result.status!=='hold_unverified_input')throw Error('FAIL actual estimator hold');
console.log(`${checks.length+1}/${checks.length+1} PASS`);
