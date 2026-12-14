// R05A: review queue over authorized, private R04B candidate descriptors. No price data or approval writes.
function createReviewQueue(){
 const allowed=new Set(["perfil_minimo_completo","incompleto","conflicto","perfil_no_definido","sin_clasificar","excluido"]);
 const present=x=>typeof x==="string"&&x.trim().length>0;
 const browse=x=>(typeof x==="number"&&Number.isFinite(x))||present(x);
 function buildReviewQueue(candidates,options={}){
  if(!Array.isArray(candidates))throw Error("Lista de candidatos inválida");
  const byKey=new Map();
  for(const item of candidates){
   if(!item||!["compra","oferta"].includes(item.source)||!present(item.id)||!allowed.has(item.profileState)||!present(item.subcategory))throw Error("Candidato inválido");
   const key=JSON.stringify([item.source,item.id]);
   if(byKey.has(key))throw Error("Identidad duplicada en la cola");
   byKey.set(key,item);
  }
  const filter=options.subcategory??null;
  if(filter!==null&&!present(filter))throw Error("Filtro inválido");
  const groups={first:[],complete:[],conflict:[],backlog:[],excluded:[]};
  const items=[];
  for(const [key,item] of byKey){
   if(filter&&item.subcategory!==filter)continue;
   let priority;
   if(item.profileState==="excluido"||item.restricted===true)priority="excluded";
   else if(item.profileState==="conflicto")priority="conflict";
   else if(item.profileState==="perfil_minimo_completo")priority="first";
   else if(item.profileState==="incompleto"&&browse(item.browseValue))priority="complete";
   else priority="backlog";
   // Existing reviews are only displayed as context; this queue cannot grant approval.
   const tasks=[];
   if(priority!=="excluded"){
    if(item.profileState==="conflicto")tasks.push("resolve_conflict");
    if(item.identityConfirmed!==true)tasks.push("confirm_manufacturer_reference");
    if(item.profileState!=="perfil_minimo_completo"||item.technicalReviewed!==true)tasks.push("verify_technical_attributes");
    if(item.unitReviewed!==true)tasks.push("confirm_price_unit");
    if(item.scopeReviewed!==true)tasks.push("confirm_supply_scope");
    if(item.commercialReviewed!==true)tasks.push("confirm_commercial_conditions");
    if(item.provenanceReviewed!==true)tasks.push("verify_document_provenance");
    if(item.restricted!==false)tasks.push("check_restrictions");
    if(item.comparabilityReviewed!==true)tasks.push("review_comparison_profile");
   }
   const entry={key,source:item.source,id:item.id,subcategory:item.subcategory,profileState:item.profileState,browseValue:browse(item.browseValue)?item.browseValue:null,priority,tasks,estimateReady:false};
   groups[priority].push(entry);
   items.push(entry);
  }
  // No ranking by actual prices, brands or suppliers. Stable ordering for reproducible review.
  const compare=(a,b)=>a.subcategory.localeCompare(b.subcategory,"es")||a.source.localeCompare(b.source)||a.id.localeCompare(b.id,"es",{numeric:true});
  for(const group of Object.values(groups))group.sort(compare);
  const familyMap=new Map();
  for(const item of items){
   const key=JSON.stringify([item.source,item.subcategory]);
   if(!familyMap.has(key))familyMap.set(key,{source:item.source,subcategory:item.subcategory,total:0,first:0,complete:0,conflict:0,backlog:0,excluded:0});
   const family=familyMap.get(key);family.total++;family[item.priority]++;
  }
  return {version:"R05A-review-v1",counts:Object.fromEntries(Object.entries(groups).map(([k,v])=>[k,v.length])),groups,bySubcategory:[...familyMap.values()].sort((a,b)=>a.subcategory.localeCompare(b.subcategory,"es")||a.source.localeCompare(b.source)),estimateReady:false};
 }
 return {buildReviewQueue};
}
export const {buildReviewQueue}=createReviewQueue();
