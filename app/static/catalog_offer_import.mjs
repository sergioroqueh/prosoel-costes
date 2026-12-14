// R03: normalized offer workbook adapter, pure and side-effect free.
// Input matrices include the header row. No storage, network or price estimation.
const H = ["Familia","Subfamilia","Marca","Referencia","Descripción ofertada","Unidad precio","Cantidad oferta","Precio oferta €/unidad","Dto.","RAEE €/unidad","Neto €/unidad","Neto + RAEE €/unidad","Importe impreso sin RAEE","Importe calculado","Diferencia importe","Fecha oferta","Validez hasta","Estado a 14/12/26","Oferta nº","Página(s) PDF","Condición comercial","Seleccionada","Observaciones","Archivo fuente"];
const C = ["Marca","Código","Familia","Descuento","Tipo / texto","Condición","Fecha oferta","Validez hasta","Oferta nº","Página PDF"];
const V = ["Oferta nº","Fecha","Referencia oferta","Páginas PDF","Páginas internas","Líneas visibles","Registros histórico","Validez hasta","Bruto extraído","RAEE extraído","Bruto PDF","RAEE PDF","Control","Notas"];
const txt = x => typeof x === "string" ? x.trim() : "";
const norm = x => txt(x).normalize("NFC").toUpperCase();
const num = x => typeof x === "number" && Number.isFinite(x);
const iso = x => {
  if (Number.isInteger(x) && x >= 61 && x <= 100000) return new Date(Date.UTC(1899,11,30)+x*86400000).toISOString().slice(0,10);
  if (typeof x === "string" && /^\d{4}-\d{2}-\d{2}$/.test(x)) {
    const d = new Date(x+"T00:00:00Z");
    if (Number.isFinite(d.getTime()) && d.toISOString().slice(0,10)===x) return x;
  }
  throw Error("Fecha inválida");
};
const optionalDate = x => x == null || x === "" ? null : iso(x);
const key = xs => JSON.stringify(xs);
const close = (a,b,tol=0.000001) => num(a)&&num(b)&&Math.abs(a-b)<=tol;
const validHash = x => typeof x==="string"&&/^[a-f0-9]{64}$/.test(x);
function checkHeader(rows, expected, dynamicStatus=false) {
  if(!Array.isArray(rows)||rows.length<1||rows.length>10001||!Array.isArray(rows[0])||rows[0].length!==expected.length) throw Error("Hoja ausente o tamaño no admitido");
  if(!expected.every((v,i)=>dynamicStatus&&i===17 ? /^Estado a \d{1,2}\/\d{1,2}\/\d{2,4}$/.test(rows[0][i]) : rows[0][i]===v)) throw Error("Cabecera no compatible");
}
export function prepareOfferBatch(input, asOf) {
  asOf=iso(asOf);
  const {provider,filename,sha256,pdf_sha256,history,conditions,control}=input;
  if(!txt(provider)||!txt(filename)||!validHash(sha256)||!validHash(pdf_sha256)) throw Error("Identidad de fuente incompleta");
  checkHeader(history,H,true);checkHeader(conditions,C);checkHeader(control,V);
  const controls=new Map(), rejected=[], rows=[], terms=[];
  for(const [i,r] of control.slice(1).entries()) {
    if(!Array.isArray(r)||r.length!==V.length||!txt(r[0])||controls.has(key([txt(r[0]),iso(r[1])]))) throw Error("Control PDF inválido en fila "+(i+5));
    controls.set(key([txt(r[0]),iso(r[1])]),txt(r[12]));
  }
  for(const [i,r] of history.slice(1).entries()) {
    const row=i+5;
    try {
      if(!Array.isArray(r)||r.length!==H.length) throw Error("Número de columnas");
      const [family,subcategory,brand,ref,description,unit,quantity,gross,discount,raee,net,total,printed,calc,difference,issued,expires,,offer,pages,condition,,notes,pdf]=r;
      if(![family,subcategory,brand,ref,description,unit,offer,pages,pdf].every(x=>txt(x))) throw Error("Campo textual obligatorio");
      if(!["ud","m","rollo 5 m","perfil 2 m"].includes(unit)) throw Error("Unidad no reconocida");
      if(![quantity,gross,discount,raee,net,total,printed,calc,difference].every(num)||quantity<=0||gross<=0||net<=0||printed<0||calc<0||raee<0||discount<0||discount>=1||!close(net,gross*(1-discount))||!close(total,net+raee)||!close(calc,quantity*net,0.011)||!close(difference,Math.abs(printed-calc),0.011)) throw Error("Precio o cálculo incoherente");
      const date=iso(issued),valid_until=optionalDate(expires);
      if(valid_until&&valid_until<date) throw Error("Validez anterior a emisión");
      const control_status=controls.get(key([txt(offer),date]));
      if(!control_status) throw Error("Oferta sin control documental");
      const identity=key([norm(provider),norm(brand),norm(ref),unit]);
      const event=key([identity,date,txt(offer)]);
      // Exact repeated offer facts are idempotent even when the PDF page or export changes.
      const fingerprint=key([event,txt(description),quantity,gross,discount,raee,net,printed,valid_until,txt(condition)]);
      const validity=date>asOf?"future":!valid_until?"unknown":valid_until<asOf?"expired":"current";
      const flags=["requires_source_review"];
      if(control_status!=="Cuadra") flags.push("incomplete_document");
      if(txt(notes)) flags.push("source_note");
      if(txt(condition)) flags.push("commercial_condition");
      if(Math.abs(difference)>0.001) flags.push("rounding_difference");
      rows.push({identity,event,fingerprint,provider:txt(provider),brand:txt(brand),reference:txt(ref),family,subcategory,description,unit,quantity,gross,discount,raee,net,total,printed,date,valid_until,validity,offer,pages,condition:txt(condition),notes:txt(notes),pdf,control_status,source_row:row,source_sha256:sha256,pdf_sha256,flags});
    } catch(e) { rejected.push({sheet:"Histórico",row,reason:e.message}); }
  }
  for(const [i,r] of conditions.slice(1).entries()) {
    try {
      if(!Array.isArray(r)||r.length!==C.length||![r[0],r[2],r[4],r[8],r[9]].every(x=>txt(x))||!(r[3]==null||(num(r[3])&&r[3]>=0&&r[3]<1))) throw Error("Condición inválida");
      const date=iso(r[6]),valid_until=optionalDate(r[7]);
      if(valid_until&&valid_until<date) throw Error("Validez anterior a emisión");
      if(!controls.has(key([txt(r[8]),date]))) throw Error("Condición sin control documental");
      terms.push({provider:txt(provider),brand:txt(r[0]),reference:txt(r[1])||null,family:r[2],discount:r[3],type:r[4],condition:txt(r[5]),date,valid_until,offer:r[8],pages:r[9],source_row:i+5,source_sha256:sha256,pdf_sha256,price:null});
    }catch(e){rejected.push({sheet:"Condiciones",row:i+5,reason:e.message});}
  }
  const exact=new Map(), events=new Map(), identities=new Map();
  for(const row of rows) {
    if(!exact.has(row.fingerprint)) exact.set(row.fingerprint,{...row,locations:[]});
    const target=exact.get(row.fingerprint);
    target.flags=[...new Set([...target.flags,...row.flags])];
    target.locations.push({source_sha256:sha256,pdf_sha256,pdf:row.pdf,pages:row.pages,source_row:row.source_row,notes:row.notes,control_status:row.control_status});
  }
  for(const row of exact.values()) {
    if(!events.has(row.event)) events.set(row.event,[]);
    events.get(row.event).push(row);
    if(!identities.has(row.identity)) identities.set(row.identity,[]);
    identities.get(row.identity).push(row);
  }
  for(const group of events.values()) if(group.length>1) for(const row of group) row.flags.push("same_offer_conflict");
  const latest=[];
  for(const group of identities.values()) {
    const dated=group.filter(r=>r.date<=asOf);
    const date=dated.reduce((d,r)=>r.date>d?r.date:d,"");
    if(!date) continue;
    const options=dated.filter(r=>r.date===date);
    // Never use offer number as a proxy for priority or silently discard same-day alternatives.
    latest.push({identity:group[0].identity,date,options,needs_review:options.length>1||options.some(r=>r.flags.length>0),eligible_for_estimate:false});
  }
  const summary={input_rows:history.length-1,valid_rows:rows.length,rejected:rejected.length,unique_observations:exact.size,exact_duplicates:rows.length-exact.size,identities:identities.size,latest_same_day_alternatives:latest.filter(x=>x.options.length>1).length,same_offer_conflicts:[...events.values()].filter(g=>g.length>1).length,terms:terms.length,latest_current:latest.filter(g=>g.options.every(r=>r.validity==="current")).length,latest_expired:latest.filter(g=>g.options.every(r=>r.validity==="expired")).length,latest_unknown_or_mixed:latest.filter(g=>!g.options.every(r=>r.validity==="current")&&!g.options.every(r=>r.validity==="expired")).length,estimate_ready:0};
  return {version:"R03A-v1",provider:txt(provider),filename,sha256,pdf_sha256,asOf,summary,rejected,observations:[...exact.values()],terms,latest};
}

// Combine successive previews without mutating them. Only accepts output of prepareOfferBatch.
// A persistent backend must independently validate facts and authorize writes.
export function mergeOfferBatches(batches, asOf) {
  asOf=iso(asOf);
  const observations=new Map(), termMap=new Map(), batchesSeen=new Set();
  let inputObservations=0, inputTerms=0;
  for(const batch of batches) {
    if(batch.version!=="R03A-v1"||batch.rejected.length) throw Error("Lote no validado o con rechazos");
    const batchKey=key([norm(batch.provider),batch.sha256,batch.pdf_sha256]);
    if(batchesSeen.has(batchKey)) continue;
    batchesSeen.add(batchKey);
    for(const row of batch.observations) {
      inputObservations++;
      if(!observations.has(row.fingerprint)) observations.set(row.fingerprint,{...row,flags:[],locations:[]});
      const target=observations.get(row.fingerprint);
      target.flags=[...new Set([...target.flags,...row.flags])];
      const locations=new Map(target.locations.map(x=>[key([x.source_sha256,x.pdf_sha256,x.source_row,x.pages]),x]));
      for(const location of row.locations) locations.set(key([location.source_sha256,location.pdf_sha256,location.source_row,location.pages]),{...location});
      target.locations=[...locations.values()];
    }
    for(const term of batch.terms) {
      inputTerms++;
      const termKey=key([norm(term.provider),norm(term.brand),term.reference,term.family,term.discount,term.type,term.condition,term.date,term.valid_until,term.offer]);
      if(!termMap.has(termKey)) termMap.set(termKey,{...term,locations:[]});
      termMap.get(termKey).locations.push({source_sha256:term.source_sha256,pdf_sha256:term.pdf_sha256,source_row:term.source_row,pages:term.pages});
    }
  }
  const events=new Map(), identities=new Map();
  for(const row of observations.values()) {
    row.validity=row.date>asOf?"future":!row.valid_until?"unknown":row.valid_until<asOf?"expired":"current";
    if(!events.has(row.event)) events.set(row.event,[]);
    events.get(row.event).push(row);
    if(!identities.has(row.identity)) identities.set(row.identity,[]);
    identities.get(row.identity).push(row);
  }
  for(const group of events.values()) if(group.length>1) for(const row of group) row.flags=[...new Set([...row.flags,"same_offer_conflict"])];
  const latest=[];
  for(const group of identities.values()) {
    const dated=group.filter(r=>r.date<=asOf);
    const date=dated.reduce((d,r)=>r.date>d?r.date:d,"");
    if(!date) continue;
    const options=dated.filter(r=>r.date===date);
    latest.push({identity:group[0].identity,date,options,needs_review:true,eligible_for_estimate:false});
  }
  return {version:"R03A-merge-v1",asOf,observations:[...observations.values()],terms:[...termMap.values()],latest,summary:{batches:batchesSeen.size,identities:identities.size,observations:observations.size,duplicate_observations:inputObservations-observations.size,terms:termMap.size,duplicate_terms:inputTerms-termMap.size,latest_same_day_alternatives:latest.filter(x=>x.options.length>1).length,same_offer_conflicts:[...events.values()].filter(g=>g.length>1).length,estimate_ready:0}};
}
