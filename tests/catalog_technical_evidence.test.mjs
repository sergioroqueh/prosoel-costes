import * as api from '../app/static/catalog_technical_evidence.mjs';
function runEvidenceChecks(api){
 const {masterCandidate,proposeTechnicalEvidence,validateMasterMatrix,exactPair}=api;
 const sha="a".repeat(64),base={row:2,brand:"MARCA TEST",reference:"0001",attributes:{power_w:"5 W",lumens:"450 lm",ip:"IP44",mounting:"Empotrada"},price:99};
 const tgt={manufacturer:"marca test",manufacturerReference:"0001",identityConfirmed:true,attributes:{power_w:5}};
 const candidate=masterCandidate(base,sha);
 const check=(name,fn)=>{if(!fn())throw Error("FAIL "+name);return name};
 return [
 check("leading zeros preserved",()=>exactPair("TEST","0001")!==exactPair("TEST","1")),
 check("no reference-only match",()=>exactPair("TEST","0001")!==exactPair("OTHER","0001")),
 check("ambiguous reference rejected",()=>exactPair("TEST","0001; 0002")===null),
 check("ambiguous brand rejected",()=>exactPair("TEST o equivalente","0001")===null),
 check("unconfirmed identity blocks enrichment",()=>proposeTechnicalEvidence({...tgt,identityConfirmed:false},[candidate]).state==="unconfirmed_identity"),
 check("single exact match proposes missing attributes",()=>{const r=proposeTechnicalEvidence(tgt,[candidate]);return r.state==="review_required"&&r.proposals.lumens.value===450&&!r.proposals.power_w&&r.proposals.ip.source.row===2}),
 check("existing contradiction blocks all proposals",()=>{const r=proposeTechnicalEvidence({...tgt,attributes:{power_w:50}},[candidate]);return r.state==="conflict"&&r.conflicts.includes("power_w")&&Object.keys(r.proposals).length===0}),
 check("duplicate candidate blocks auto selection",()=>proposeTechnicalEvidence(tgt,[candidate,candidate]).state==="ambiguous_master"),
 check("HERMAFER restriction blocks candidate",()=>proposeTechnicalEvidence(tgt,[masterCandidate({...base,restriction:"HERMAFER excluido del precio general"},sha)]).state==="no_exact_match"),
 check("HERMAFER client blocks candidate",()=>masterCandidate({...base,client:"HERMAFER"},sha).reviewState==="restricted"),
 check("multiple powers not parsed as single",()=>!masterCandidate({...base,attributes:{power_w:"5 W; 50 W"}},sha).attributes.power_w),
 check("price never transferred and estimate remains false",()=>!JSON.stringify(candidate).includes('"price"')&&!candidate.estimateReady&&!proposeTechnicalEvidence(tgt,[candidate]).estimateReady),
 check("exact matrix headers and source row",()=>{const m=[["Marca detectada","Ref. fabricante","Montaje","Potencia","Flujo luminoso","CCT","CRI","IP","Cliente fuente","Restricción"],["MARCA TEST","0001","Empotrada","5 W","450 lm","4000 K","80","IP44","GENERAL",null]];return validateMasterMatrix(m,sha)[0].attributes.cct_k.value===4000&&validateMasterMatrix(m,sha)[0].source.row===2}),
 check("bad headers rejected",()=>{try{validateMasterMatrix([["Ref. fabricante"]],sha);return false}catch{return true}})
 ];
}
const results=runEvidenceChecks(api); console.log(`${results.length}/${results.length} PASS`);
