// R05B: private snapshot contract adapter. No authorization or final approvals in this pure module.
function createAdapter(){
 const obj=x=>x!==null&&typeof x==="object"&&!Array.isArray(x);
 const text=x=>typeof x==="string"&&x.trim()!=="";
 const hash=x=>typeof x==="string"&&/^[a-f0-9]{64}$/.test(x);
 const sourceKey=x=>["purchase","offer"].includes(x);
 const validId=x=>typeof x==="string"&&/^[1-9][0-9]{0,18}$/.test(x);
 const finite=x=>typeof x==="number"&&Number.isFinite(x);
 function reviewDate(ts){
  if(typeof ts!=="string")return null;
  const d=new Date(ts);
  if(!Number.isFinite(d.getTime()))return null;
  const parts=new Intl.DateTimeFormat("en-CA",{year:"numeric",month:"2-digit",day:"2-digit",timeZone:"Europe/Madrid"}).formatToParts(d);
  const p=t=>parts.find(x=>x.type===t)?.value;
  return `${p("year")}-${p("month")}-${p("day")}`;
 }
 function adaptSnapshot(entries){
  if(!Array.isArray(entries))throw Error("Snapshot inválido");
  const seen=new Set(),identityRevisions=new Map(),rows=[],summary={purchase:0,offer:0,pending:0,reviewed:0,stale:0,draft:0,rejected:0,conflict:0,sourceBlocked:0};
  for(const entry of entries){
   const o=entry?.observation;
   if(!obj(o)||!sourceKey(o.source)||!validId(o.observation_id)||!text(o.commercial_identity)||!hash(o.fact_revision)||!hash(o.identity_revision)||!obj(o.fact)||typeof o.source_eligible!=="boolean")throw Error("Observación de snapshot inválida");
   const id=`${o.source}:${o.observation_id}`,group=JSON.stringify([o.source,o.commercial_identity]);
   if(seen.has(id))throw Error("Observación duplicada");
   seen.add(id);
   if(identityRevisions.has(group)&&identityRevisions.get(group)!==o.identity_revision)throw Error("Revisiones divergentes de identidad");
   identityRevisions.set(group,o.identity_revision);
   const rev=`${o.fact_revision}:${o.identity_revision}`;
   // Latest event supplied by the privileged server read, not by a client assertion.
   const event=entry.latestEvent??null;
   if(event!==null&&(!obj(event)||!validId(event.id)||event.source!==o.source||event.observation_id!==o.observation_id||!hash(event.fact_revision)||!hash(event.identity_revision)||!["draft","reviewed","rejected","conflict"].includes(event.decision)||!obj(event.evidence)))throw Error("Evento inválido");
   const state=!event?"pending":event.fact_revision!==o.fact_revision||event.identity_revision!==o.identity_revision||event.profile_version!=="R05A-v1"?"stale":event.decision;
   const reviewed=state==="reviewed";
   const evidence=reviewed?event.evidence:{};
   const f=o.fact;
   const provenance=o.source==="purchase"?{document:f.source_file??null,locator:f.source_row==null?null:`row:${f.source_row}`}:
    {document:f.provenance?.[0]?.file??null,locator:f.provenance?.[0]?.row==null?null:`${f.provenance[0].sheet}:${f.provenance[0].row}`};
   const attributes=obj(evidence.attributes)?evidence.attributes:{};
   const attributeEvidence=obj(evidence.attributeEvidence)?Object.fromEntries(Object.entries(evidence.attributeEvidence).map(([k,v])=>[k,{...v,reviewed:false}])):{};
   const rawUnit=o.source==="offer"?f.unit:null;
   const unit=reviewed&&text(evidence.unit)&&(o.source!=="offer"||evidence.unit===rawUnit)?evidence.unit:null;
   const blocked=!o.source_eligible||!o.observation_date||(reviewed&&o.source==="offer"&&unit===null);
   summary[o.source]++;summary[state]++;if(blocked)summary.sourceBlocked++;
   rows.push({
    source:o.source,observationId:id,commercialIdentity:o.commercial_identity,revision:rev,
    date:o.observation_date??null,validUntil:o.source==="offer"?f.valid_until??null:null,
    supplier:o.source==="purchase"?f.supplier??null:f.provider??null,
    net:finite(f.net)?f.net:null,raee:o.source==="offer"&&finite(f.raee)?f.raee:null,
    provenance,sourceProvenance:o.source==="offer"&&Array.isArray(f.provenance)?f.provenance:[],
    manufacturer:evidence.manufacturer??null,manufacturerReference:evidence.manufacturerReference??null,
    identityConfirmed:false,subcategory:evidence.subcategory??null,attributes,attributeEvidence,
    unit,scope:evidence.scope??"unknown",restricted:evidence.restriction==="unrestricted"?false:null,
    currency:"EUR",priceBasis:evidence.priceBasis??null,
    quantityRule:obj(evidence.quantityRule)?{...evidence.quantityRule,confirmed:false}:null,
    profileState:state==="conflict"?"conflict":"candidate",
    review:{status:state==="reviewed"?"reviewed":"pending",observationId:id,revision:rev,reviewedBy:event?.reviewer_id??null,reviewedOn:reviewDate(event?.reviewed_at),technical:false,unit:false,commercial:false,comparability:false},
    reviewState:state,sourceEligible:o.source_eligible,sourceBlocked:blocked,estimateReady:false
   });
  }
  return {version:"R05B-adapter-v1",rows,summary,completeAuthorizedSet:false,estimateReady:false};
 }
 function previewEstimate(entries,query,estimate){
  if(typeof estimate!=="function")throw Error("Motor no disponible");
  const adapted=adaptSnapshot(entries);
  // R05B has no final approval state and no authoritative complete snapshot endpoint.
  // Never unlock based on client flags, review state, a count, or input manifest.
  const result=estimate(adapted.rows,query,{completeAuthorizedSet:false});
  return {result,reviewSummary:adapted.summary,estimateReady:false};
 }
 return {adaptSnapshot,previewEstimate};
}
export const {adaptSnapshot,previewEstimate}=createAdapter();
