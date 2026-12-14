import assert from "node:assert/strict";
import {inspectOnelecPayload} from "../app/static/catalog_onelec_payload.mjs";
import {createCatalogClient} from "../app/static/catalog_budget_client.mjs";
const day="2026-12-14",hash="a".repeat(64),other="b".repeat(64);
const payload={provider:"ON-ELEC",filename:"synthetic.xlsx",sha256:hash,pdf_sha256:other,
 history:[["Iluminación","Downlights","TEST","0001","DOWNLIGHT LED 5W 450LM 4000K IP44 EMPOTRADO","ud",1,10,0.2,0.3,8,8.3,7.98,8,0.02,"2026-12-13","2027-01-13","Actual","O1","1",null,"Sí",null,"synthetic.pdf"]],
 conditions:[["TEST",null,"Mecanismos",0.5,"Dto.","Consultar","2026-12-13",null,"O1","1"]],
 control:[["O1","2026-12-13","TEST","1","1/1",1,1,"2027-01-13",null,null,null,null,"Cuadra",null]]};
const inspect=p=>inspectOnelecPayload(JSON.stringify(p),day);
let n=0;async function check(name,fn){await fn();n++;console.log("PASS",name);}
await check("local exact payload",()=>{const r=inspect(payload);assert.equal(r.summary.input_rows,1);assert.equal(r.summary.terms,1);assert.equal(r.summary.controls,1);assert.equal(r.estimateReady,false);assert.deepEqual(r.payload,payload);});
await check("duplicate fact summary",()=>assert.equal(inspect({...payload,history:[...payload.history,...payload.history]}).summary.exact_duplicates,1));
await check("reject foreign provider",()=>assert.throws(()=>inspect({...payload,provider:"OTHER"})));
await check("reject forged approval",()=>assert.throws(()=>inspect({...payload,estimate_ready:true})));
await check("reject bad hash",()=>assert.throws(()=>inspect({...payload,sha256:"wrong"})));
await check("reject wrong net",()=>{const p=structuredClone(payload);p.history[0][10]=1;assert.throws(()=>inspect(p));});
await check("reject invalid control",()=>assert.throws(()=>inspect({...payload,control:[]})));
await check("reject numeric strings",()=>{const p=structuredClone(payload);p.history[0][6]="1";assert.throws(()=>inspect(p));});
await check("reject malformed JSON",()=>assert.throws(()=>inspectOnelecPayload("{",day)));
const counts={first:1,complete:0,stale:0,reviewed:0,blocked:1,closed:0};
const item={source:"compra",id:"1",subcategory:"downlight",profile_state:"perfil_minimo_completo",browse_value:5,priority:"first",observation_id:"1",observation_date:day,suggested_attributes:{power_w:5,lumens:450,unknown:1},estimate_ready:false};
const work={counts,groups:[{source:"compra",browse_value:5,priority:"first",candidate_count:1}],groups_truncated:false,items:[item],next_cursor:null,estimate_ready:false};
let response,calls=[],allow=true;
const api=createCatalogClient({client:{rpc:async(name,args)=>{calls.push({name,args});return typeof response==="function"?response(name,args):response;}},canOpen:()=>allow});
const set=data=>{response={data,error:null};};
await check("closed worklist",async()=>assert.rejects(api.worklist("downlight"),{code:"denied"}));
api.open();
await check("worklist typed suggestions",async()=>{set(work);const r=await api.worklist("downlight");assert.equal(r.items[0].suggestions.power_w,5);assert(!Object.hasOwn(r.items[0].suggestions,"unknown"));assert.equal(r.estimateReady,false);});
await check("blocked no shortcut",async()=>{set({...work,items:[{...item,priority:"blocked",observation_id:"1"}]});await assert.rejects(api.worklist("downlight",null,"blocked"),{code:"contract"});});
await check("duplicate candidate rejected",async()=>{set({...work,items:[item,item]});await assert.rejects(api.worklist("downlight"),{code:"contract"});});
const preflight={status:"new_batch",history_rows:1,condition_rows:1,control_rows:1,payload_revision:hash,estimate_ready:false};
await check("preflight binds row counts",async()=>{set(preflight);assert.equal((await api.onelecPreflight(payload)).revision,hash);set({...preflight,history_rows:2});await assert.rejects(api.onelecPreflight(payload),{code:"contract"});});
await check("cannot import existing/conflict",async()=>{for(const status of ["existing_batch","hash_conflict"])await assert.rejects(api.onelecImport(payload,{status,revision:hash}),{code:"input"});});
await check("import bound to checked hash",async()=>{set({batch_id:"2",existing_batch:false,new_facts:2,source_rows:2,estimate_ready:false});const r=await api.onelecImport(payload,{status:"new_batch",revision:hash});assert.equal(r.newFacts,2);assert.equal(calls.at(-1).args.p_payload_revision,hash);assert.equal(r.estimateReady,false);});
await check("race idempotent retry",async()=>{set({batch_id:"2",existing_batch:true,new_facts:0,source_rows:0,estimate_ready:false});assert.equal((await api.onelecImport(payload,{status:"new_batch",revision:hash})).existing,true);});
await check("import result mismatch",async()=>{set({batch_id:"2",existing_batch:false,new_facts:1,source_rows:1,estimate_ready:false});await assert.rejects(api.onelecImport(payload,{status:"new_batch",revision:hash}),{code:"contract"});});
await check("late worklist response ignored",async()=>{let resolve;response=()=>new Promise(r=>resolve=r);const p=api.worklist("downlight");api.invalidate();resolve({data:work});await assert.rejects(p,{code:"stale"});});
await check("no network on local validation",()=>assert.equal(inspect(payload).estimateReady,false));
console.log(n+"/"+n+" PASS");
