import { unzipSync, strFromU8 } from "npm:fflate@0.8.2";
import { XMLParser } from "npm:fast-xml-parser@4.5.3";

// OOXML reader (strict): keeps per-line green fill + merged FINALIZADO SI.
// This module never writes to Drive or Supabase and never interprets free-text notes as delivery proof.
const parser=new XMLParser({
  ignoreAttributes:false, attributeNamePrefix:"@_", textNodeName:"#text",
  parseTagValue:false, parseAttributeValue:false, trimValues:false, removeNSPrefix:true
});
const items=x=>x===undefined||x===null?[]:Array.isArray(x)?x:[x];
const val=x=>x===undefined||x===null?"":typeof x==="object"?String(x["#text"]??""):String(x);
const GREEN=new Set(["FFD9EAD3","FF92D050","FF93C47D","FF00B050"]);
function fail(msg){throw new Error("xlsx_"+msg);}
function excelDate(raw){
  if(raw===null||raw===undefined||raw==="")return null;
  if(/^\d{4}-\d{2}-\d{2}/.test(String(raw)))return String(raw).slice(0,10);
  const days=Number(raw);
  if(!Number.isFinite(days)||days<30000||days>80000)return null;
  return new Date(Date.UTC(1899,11,30)+Math.trunc(days)*86400000).toISOString().slice(0,10);
}
function refCol(ref){return String(ref||"").match(/^[A-Z]+/)?.[0]||"";}
function cellText(node,ss){
  if(!node)return "";
  if(node["@_t"]==="inlineStr")return val(node.is?.t)||items(node.is?.r).map(r=>val(r.t)).join("");
  const value=val(node.v);
  if(node["@_t"]==="s") {
    const i=Number(value);
    if(!Number.isInteger(i)||i<0||i>=ss.length)fail("invalid_shared_string_index");
    return ss[i];
  }
  return value;
}
function sharedText(si){
  if(si.t!==undefined)return val(si.t);
  return items(si.r).map(x=>val(x.t)).join("");
}
function normalizeRef(raw){
  const t=String(raw||"").trim();
  if(!t)return "";
  // String cells may contain meaningful leading zeros (e.g. albarán 038750).
  // Scientific-notation numeric cells are normalized separately below.
  if(/^0\d+$/.test(t)) return t;
  if(/^-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?$/.test(t)) {
    const n=Number(t);
    if(Number.isSafeInteger(n))return String(n);
  }
  return t;
}
function dateOrNull(node,ss){return excelDate(cellText(node,ss));}
function parseWorkbookEntry(bytes,path){
  const xml=bytes[path];
  if(!xml)fail("missing_"+path.replace(/[^a-z0-9]/gi,"_"));
  return parser.parse(strFromU8(xml));
}
// Strict date validation for order headers; no date is inferred or written.
function checkedOrderDate(raw){
  const date=excelDate(raw);
  if(!date)return null;
  const time=Date.parse(date+"T00:00:00Z");
  if(!Number.isFinite(time)||new Date(time).toISOString().slice(0,10)!==date)return null;
  const serial=(time-Date.UTC(1899,11,30))/86400000;
  return serial>=30000&&serial<=80000?date:null;
}
export function readPedidosXlsx(buffer,options={}){
  if(buffer.byteLength>12_000_000)fail("file_too_large");
  let files;
  try{files=unzipSync(new Uint8Array(buffer));}catch{fail("invalid_zip");}
  const workbook=parseWorkbookEntry(files,"xl/workbook.xml");
  const sheetNames=items(workbook.workbook?.sheets?.sheet).map(s=>s["@_name"]);
  if(sheetNames.length!==1||sheetNames[0]!=="PEDIDOS")fail("unexpected_sheet_structure");
  // Existing approved pilot has the sole PEDIDOS worksheet as sheet1.xml.
  // Reject other layouts until explicitly validated; never guess a worksheet.
  const sheet=parseWorkbookEntry(files,"xl/worksheets/sheet1.xml").worksheet;
  if(!sheet)fail("worksheet_not_found");
  const strings=files["xl/sharedStrings.xml"]?
    items(parseWorkbookEntry(files,"xl/sharedStrings.xml").sst?.si).map(sharedText):[];
  const styles=parseWorkbookEntry(files,"xl/styles.xml").styleSheet;
  const fillList=items(styles?.fills?.fill);
  const xfList=items(styles?.cellXfs?.xf);
  const greenFillIds=new Set();
  for(let i=0;i<fillList.length;i++){
    const color=String(fillList[i]?.patternFill?.fgColor?.["@_rgb"]||"").toUpperCase();
    if(GREEN.has(color))greenFillIds.add(i);
  }
  // A newly created work book may contain no green-formatted cells yet.
  // getIsGreen then stays false, so no receipt is inferred without green + SI.
  const getIsGreen=c=>{
    if(!c)return false;
    const style=xfList[Number(c["@_s"]||0)];
    const fill=Number(style?.["@_fillId"]??0);
    return greenFillIds.has(fill);
  };
  const rowMap=new Map();
  for(const r of items(sheet.sheetData?.row)){
    const rowNum=Number(r["@_r"]);
    if(!Number.isInteger(rowNum))continue;
    const cells=new Map();
    for(const c of items(r.c)){
      const col=refCol(c["@_r"]);if(col)cells.set(col,c);
    }
    rowMap.set(rowNum,cells);
  }
  const read=(n,col)=>cellText(rowMap.get(n)?.get(col),strings).trim();
  if(read(2,"M").toUpperCase()!=="FINALIZADO" ||
     read(2,"H").toUpperCase()!=="CONCEPTO" ||
     read(2,"F").toUpperCase()!=="UDS.")fail("unexpected_headers");

  const mergedSi=new Map();
  for(const m of items(sheet.mergeCells?.mergeCell)){
    const match=String(m["@_ref"]||"").match(/^M(\d+):M(\d+)$/i);
    if(!match)continue;
    const from=Number(match[1]),to=Number(match[2]);
    if(to<from||to-from>1000)fail("bad_merged_status");
    const status=read(from,"M").toUpperCase();
    if(status!=="SI")continue;
    for(let row=from;row<=to;row++) {
      if(mergedSi.has(row))fail("overlapping_status_merges");
      mergedSi.set(row,true);
    }
  }
  const allRows=[...rowMap.keys()].sort((a,b)=>a-b);
  const orders=[],validation_details=[],seenReferences=new Set();
  let current=null;
  for(const row of allRows){
    if(row<3)continue;
    const id=read(row,"A");
    if(/^\d{2}\/\d{1,5}(?:\.\d{1,3})?(?:-[A-Za-z0-9]+)?$/.test(id)) {
      if(seenReferences.has(id))fail("duplicate_order_reference");
      seenReferences.add(id);
      const rawDate=read(row,"B");
      const date=checkedOrderDate(rawDate);
      if(!date){
        if(!options.isolateInvalidDates)fail("missing_order_date_"+row);
        const requested=checkedOrderDate(read(row,"I"));
        const suggested=requested&&requested.slice(2,4)===id.slice(0,2)?requested:null;
        validation_details.push({code:rawDate?"invalid_order_date":"missing_order_date",
          order_reference:id,row,cell:"B"+row,field:"Fecha de pedido",current:rawDate.slice(0,200),
          suggested_value:suggested,suggestion_source:suggested?"Fecha de solicitud (I"+row+")":null,
          reason:rawDate?"Fecha no reconocida o fuera del intervalo admitido.":"Falta la fecha de pedido."});
      }
      current={source_row:row,order_reference:id,order_date:date,
        supplier:read(row,"C"),responsible:read(row,"D"),
        delivery_location:read(row,"E"),drive_finalized:false,
        reception_date:null,lines:[]};
      orders.push(current);
    } else if(id && /^\d{2}\//.test(id)) {
      fail("unrecognized_order_reference_"+row);
    }
    if(!current)continue;
    const description=read(row,"H");
    const qtyText=read(row,"F");
    if(!description||!qtyText)continue;
    // Only literal unit labels with unambiguous numeric quantities are normalized.
    // Never infer package sizes, e.g. "2 cajas (24)" remains blocked for review.
    const unitMatch=qtyText.match(/^(\d+(?:[.,]\d+)?)\s*(?:ud(?:s)?\.?|unidad(?:es)?\.?)$/i);
    const qty=Number((unitMatch?unitMatch[1]:qtyText).replace(",","."));
    if(!Number.isFinite(qty)||qty<0)fail("invalid_quantity_"+row);
    const lineSi=read(row,"M").toUpperCase()==="SI" || mergedSi.get(row)===true;
    const green=getIsGreen(rowMap.get(row)?.get("H"));
    const line={source_row:row,reference:normalizeRef(read(row,"G")),
      description,requested_qty:qty,albaran:normalizeRef(read(row,"J")),
      observations:read(row,"K"),
      source_green:green,source_si:lineSi,drive_line_finalized:green&&lineSi};
    current.lines.push(line);
    const rec=dateOrNull(rowMap.get(row)?.get("L"),strings);
    if(rec)current.reception_date=rec;
  }
  for(const o of orders) {
    if(!o.lines.length)fail("order_without_lines_"+o.source_row);
    o.drive_finalized=o.lines.every(l=>l.drive_line_finalized);
  }
  if(!orders.length)fail("no_orders");
  if(orders.length>20000)fail("too_many_orders");
  const rowCount=orders.reduce((n,o)=>n+o.lines.length,0);
  if(rowCount>120000)fail("too_many_lines");
  // Quarantine entire groups after validating all identities and quantities.
  const accepted=orders.filter(o=>o.order_date!==null);
  const acceptedLines=accepted.reduce((n,o)=>n+o.lines.length,0);
  return {orders:accepted,validation_details:validation_details.slice(0,40),
    quarantined_references:validation_details.map(d=>d.order_reference),summary:{
    orders:accepted.length,lines:acceptedLines,
    quarantined_orders:validation_details.length,quarantined_lines:rowCount-acceptedLines,
    completed:accepted.filter(o=>o.drive_finalized).length,
    partial:accepted.filter(o=>!o.drive_finalized&&o.lines.some(l=>l.drive_line_finalized)).length,
    noneReceived:accepted.filter(o=>o.lines.every(l=>!l.drive_line_finalized)).length,
    received:accepted.reduce((n,o)=>n+o.lines.filter(l=>l.drive_line_finalized).length,0)
  }};
}

export function compareSource(orders,existingOrders,existingLines,options={}){
  const indexed=new Map(existingOrders.map(o=>[o.order_reference,o]));
  const linesByOrder=new Map();
  const lastExistingOrderRow=Math.max(0,...existingOrders.map(o=>Number(o.source_row)||0));
  const lastExistingLineRow=Math.max(0,...existingLines.map(l=>Number(l.source_row)||0));
  const lastRow=Math.max(lastExistingOrderRow,lastExistingLineRow);
  for(const line of existingLines){
    if(!linesByOrder.has(line.order_id))linesByOrder.set(line.order_id,[]);
    linesByOrder.get(line.order_id).push(line);
  }
  const counters={new_orders:0,removed_orders:0,new_lines:0,missing_lines:0,row_moved:0,changed_status:0,changed_quantity:0,changed_reference:0,changed_observations:0,changed_albarans:0,changed_order_dates:0};
  const examples=[],review_details=[],date_details=[],albaranDetails=[];
  let review_total=0;
  const clip=x=>x==null?"":String(x).slice(0,200);
  const detail=(order,row,col,field,previous,current,reason)=>({order_reference:clip(order),row:Number(row)||null,cell:col&&Number(row)>0?col+row:null,field,previous:clip(previous),current:clip(current),reason});
  const issue=(...args)=>{review_total++;if(review_details.length<40)review_details.push(detail(...args));};
  const dateDetail=(...args)=>{if(date_details.length<40)date_details.push(detail(...args));};
  const desc=x=>String(x||"").replace(/^ +| +$/g,"").replace(/\s+/g," ");
  const sig=l=>String(l.reference||"").toUpperCase()+"|"+String(l.description||"").trim().replace(/\s+/g," ").toUpperCase();
  const seen=new Set();
  for(const order of orders){
    const ref=order.order_reference,row=Number(order.source_row);
    if(seen.has(ref))throw new Error("xlsx_duplicate_order_reference");
    seen.add(ref);
    const known=indexed.get(ref);
    if(!known){
      counters.new_orders++;
      if(examples.length<8)examples.push(ref+" nuevo");
      if(row<=lastRow)issue(ref,row,"A","Pedido nuevo","",ref,"Pedido nuevo insertado antes del final del libro");
      continue;
    }
    if(Number(known.source_row)!==row){
      counters.row_moved++;issue(ref,row,"A","Fila de pedido",known.source_row,row,"El pedido ha cambiado de fila");
    }
    for(const [field,col,label] of [["supplier","C","Almacén"],["responsible","D","Responsable"],["delivery_location","E","Entrega"]]){
      if(known[field]!==undefined&&order[field]!==undefined&&known[field]!==order[field])issue(ref,row,col,label,known[field],order[field],"Dato de identificación del pedido modificado");
    }
    const oldLines=(linesByOrder.get(known.id)||[]).sort((a,b)=>a.source_row-b.source_row),nowLines=order.lines;
    const dateChanged=known.order_date!=null&&order.order_date!=null&&known.order_date!==order.order_date;
    if(dateChanged){
      counters.changed_order_dates++;
      dateDetail(ref,row,"B","Fecha de pedido",known.order_date,order.order_date,"Fecha detectada; solo se aplica con identidad y cantidades intactas");
      if(options.priority_from&&order.order_date<options.priority_from)issue(ref,row,"B","Fecha de pedido",known.order_date,order.order_date,"La fecha cruza el límite de revisión histórica");
      if(oldLines.length!==nowLines.length)issue(ref,row,"B","Fecha de pedido",known.order_date,order.order_date,"La fecha y el número de materiales cambiaron simultáneamente");
    }
    if(oldLines.length!==nowLines.length){
      if(nowLines.length>oldLines.length)counters.new_lines+=nowLines.length-oldLines.length;
      else counters.missing_lines+=oldLines.length-nowLines.length;
    }
    const oldBySig=new Map(),oldByRow=new Map(oldLines.map(l=>[Number(l.source_row),l])),nowRows=new Set();
    for(const l of oldLines){const k=sig(l);if(!oldBySig.has(k))oldBySig.set(k,[]);oldBySig.get(k).push(l);}
    const unmatched=[];
    for(const n of nowLines){
      const nr=Number(n.source_row),atRow=oldByRow.get(nr);
      if(nowRows.has(nr))issue(ref,nr,null,"Fila de material",nr,nr,"Fila repetida en el snapshot");
      nowRows.add(nr);
      if(atRow){
        if(String(atRow.reference||"")!==String(n.reference||""))issue(ref,nr,"G","Referencia",atRow.reference,n.reference,"Referencia de material modificada");
        if(desc(atRow.description)!==desc(n.description))issue(ref,nr,"H","Descripción",atRow.description,n.description,"Descripción de material modificada");
        if(dateChanged&&Number(atRow.requested_qty)!==Number(n.requested_qty))issue(ref,nr,"F","Cantidad",atRow.requested_qty,n.requested_qty,"La cantidad cambió a la vez que la fecha del pedido");
        if(atRow.drive_line_finalized===true&&n.drive_line_finalized===false)issue(ref,nr,"M","Recepción","Recibido","No recibido","Una recepción confirmada no puede reabrirse automáticamente");
      }else if(dateChanged)issue(ref,nr,null,"Material nuevo o desplazado","",n.reference||n.description,"La fecha cambió junto con las filas de material");
      const prev=oldBySig.get(sig(n))?.shift();
      if(!prev){unmatched.push(n);continue;}
      if(Number(prev.source_row)!==nr){counters.row_moved++;issue(ref,nr,null,"Fila de material",prev.source_row,nr,"Material desplazado de fila");}
      if(Boolean(prev.drive_line_finalized)!==n.drive_line_finalized)counters.changed_status++;
      if(Number(prev.requested_qty)!==n.requested_qty)counters.changed_quantity++;
      if(String(prev.observations||"")!==String(n.observations||""))counters.changed_observations++;
      if(String(prev.albaran||"")!==String(n.albaran||"")){
        counters.changed_albarans++;
        if(albaranDetails.length<40)albaranDetails.push([ref,nr,"J","Albarán",prev.albaran,n.albaran,"Muchos albaranes modificados simultáneamente"]);
      }
    }
    // Solo admitir líneas NUEVAS al final del último pedido ya importado.
    const remainingOriginal=[...oldBySig.values()].reduce((sum,items)=>sum+items.length,0);
    const appendedSafely=unmatched.length>0&&Number(known.source_row)===lastExistingOrderRow&&remainingOriginal===0&&nowLines.length===oldLines.length+unmatched.length&&unmatched.every(line=>Number(line.source_row)>lastExistingLineRow);
    if(unmatched.length&&!appendedSafely){
      counters.changed_reference+=unmatched.length;
      for(const n of unmatched)if(!oldByRow.has(Number(n.source_row)))issue(ref,n.source_row,null,"Material nuevo o desplazado","",n.reference||n.description,"No es una ampliación segura al final del último pedido");
    }
    for(const old of oldLines)if(!nowRows.has(Number(old.source_row)))issue(ref,old.source_row,null,"Material ausente",old.reference||old.description,"","Falta una fila de material previamente importada");
  }
  const quarantined=new Set(options.quarantined_references||[]);
  for(const known of existingOrders)if(!seen.has(known.order_reference)&&!quarantined.has(known.order_reference)){
    counters.removed_orders++;issue(known.order_reference,known.source_row,"A","Pedido ausente",known.order_reference,"","Pedido eliminado o renumerado; fila anterior");
  }
  if(counters.changed_albarans>20)for(const d of albaranDetails)issue(...d);
  return {counts:counters,examples,review_details,review_total,date_details,requires_review:quarantined.size>0||review_total>0||counters.row_moved>0||counters.missing_lines>0||counters.changed_reference>0||counters.removed_orders>0||counters.changed_albarans>20};
}
