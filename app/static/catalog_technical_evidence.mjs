// R04B: pure evidence candidates from the private lighting master matrix. Never import prices or approve an identity.
function cleanText(x){return typeof x==="string"?x.trim().normalize("NFC"):""}

function exactPair(brand,reference){
 const b=cleanText(brand),r=cleanText(reference);
 if(!b||!r||b.length>200||r.length>200||/[;\n\r]/.test(b+r)||/\b(equivalente|similar|o bien)\b/i.test(b)||!/[a-záéíóúñ]{2}/i.test(b)||!/\d/.test(r)||!/^[A-Za-z0-9][A-Za-z0-9._/-]*[A-Za-z0-9]$/.test(r))return null;
 return JSON.stringify([b.toUpperCase(),r.toUpperCase()]);
}

function masterCandidate(row,documentSha256){
 if(!row||!Number.isInteger(row.row)||row.row<2||typeof documentSha256!=="string"||!/^[a-f0-9]{64}$/.test(documentSha256))throw Error("Fuente inválida");
 const pair=exactPair(row.brand,row.reference),restriction=cleanText(row.restriction);
 const blocked=!!restriction||cleanText(row.client).toUpperCase()==="HERMAFER";
 const source={kind:"master_lighting",documentSha256,sheet:"01_CATALOGO",row:row.row,restriction:blocked?"restricted":"none"};
 const attrs={};
 const patterns={power_w:/^(\d+(?:[.,]\d+)?)\s*W$/i,lumens:/^(\d+(?:[.,]\d+)?)\s*LM$/i,cct_k:/^(\d{4})\s*K$/i,cri:/^(\d{1,3})$/i,ip:/^IP\s*([0-6][0-9])$/i};
 for(const [k,re] of Object.entries(patterns)){
  const raw=cleanText(row.attributes?.[k]);const m=raw.match(re);
  if(!m)continue;
  const val=k==="ip"?m[1]:Number(m[1].replace(",","."));
  if(k!=="ip"&&(!Number.isFinite(val)||val<=0||(k==="cri"&&val>100)))continue;
  attrs[k]={value:val,raw,source,reviewState:"candidate"};
 }
 const mount=cleanText(row.attributes?.mounting).toUpperCase();
 const mountMap={EMPOTRADA:"EMPOTRADO",EMPOTRADO:"EMPOTRADO",EMPOTRABLE:"EMPOTRADO",SUPERFICIE:"SUPERFICIE",SUSPENDIDA:"SUSPENDIDO",SUSPENDIDO:"SUSPENDIDO"};
 if(Object.prototype.hasOwnProperty.call(mountMap,mount))attrs.mounting={value:mountMap[mount],raw:row.attributes.mounting,source,reviewState:"candidate"};
 return {pair,source,attributes:attrs,reviewState:blocked?"restricted":pair?"candidate":"invalid_identity",identityConfirmed:false,estimateReady:false};
}

function proposeTechnicalEvidence(target,masterRows){
 if(!target||!Array.isArray(masterRows))throw Error("Entrada inválida");
 const pair=exactPair(target.manufacturer,target.manufacturerReference);
 const result={state:"unconfirmed_identity",proposals:{},conflicts:[],estimateReady:false};
 if(!pair||target.identityConfirmed!==true)return result;
 const matches=masterRows.filter(r=>r.pair===pair&&r.reviewState==="candidate"&&r.source?.restriction==="none");
 if(matches.length!==1)return {...result,state:matches.length?"ambiguous_master":"no_exact_match"};
 const row=matches[0];
 for(const [key,e] of Object.entries(row.attributes)){
  if(Object.prototype.hasOwnProperty.call(target.attributes??{},key)){
   if(target.attributes[key]!==e.value)result.conflicts.push(key);
  }else result.proposals[key]={...e,reviewState:"candidate"};
 }
 return {...result,state:result.conflicts.length?"conflict":"review_required",proposals:result.conflicts.length?{}:result.proposals};
}

function validateMasterMatrix(matrix,sha){
 if(!Array.isArray(matrix)||matrix.length<1)throw Error("Matriz inválida");
 const required=["Marca detectada","Ref. fabricante","Montaje","Potencia","Flujo luminoso","CCT","CRI","IP","Cliente fuente","Restricción"];
 const h=matrix[0];
 if(!Array.isArray(h)||required.some(x=>h.filter(v=>v===x).length!==1))throw Error("Cabecera no compatible");
 const at=(r,key)=>r[h.indexOf(key)];
 return matrix.slice(1).map((r,i)=>{
  if(!Array.isArray(r)||r.length!==h.length)throw Error("Fila incompleta");
  return masterCandidate({row:i+2,brand:at(r,"Marca detectada"),reference:at(r,"Ref. fabricante"),client:at(r,"Cliente fuente"),restriction:at(r,"Restricción"),attributes:{mounting:at(r,"Montaje"),power_w:at(r,"Potencia"),lumens:at(r,"Flujo luminoso"),cct_k:at(r,"CCT"),cri:at(r,"CRI"),ip:at(r,"IP")}},sha);
 });
}
export {exactPair,masterCandidate,proposeTechnicalEvidence,validateMasterMatrix};
