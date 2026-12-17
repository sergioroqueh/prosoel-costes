import {buildTrackingClaimGroups, downloadTrackingClaimsXlsx} from "./tracking_export.js?v=20261105-decimal-v3";

// Seguimiento de pedidos: lectura del snapshot privado y cierres manuales auditables.
// Nunca introduce datos de Drive directamente en el repositorio publico.
export function interpretTrackingObservation(raw, requested) {
  const text = String(raw || "").trim();
  if (!text) return {kind:"none", received:null, description:"Sin cantidad anotada"};
  const match = text.match(/^(?:recibid[oa]s?\s*:?\s*)?(\d+(?:[.,]\d+)?)\s*(ud(?:s)?\.?|unidades|m\.?|metros?)$/i);
  if (!match) return {kind:"review", received:null, description:"Observación libre: revisar antes de cuantificar"};
  const value = Number(match[1].replace(",","."));
  if (!Number.isFinite(value) || value < 0 || requested == null || value > Number(requested))
    return {kind:"review", received:null, description:"Cantidad anotada incompatible: revisar"};
  return {kind:"probable", received:value, description:"Cantidad anotada, pendiente de verificar"};
}

export function trackingEffectiveState(order, decision) {
  if (order.drive_finalized) return "closed_drive";
  if (decision && decision.decision === "closed") return "closed_manual";
  return "open";
}

// Contrato de recepción de este Excel: material verde Y SI (incluyendo SI combinado).
export function trackingLineDelivered(line) {
  return Boolean(line && line.source_green === true && line.source_si === true && line.drive_line_finalized === true);
}

// Orden dentro del período: primero fecha, después número de pedido natural.
// El número de pedido desempata los pedidos con la misma fecha, incluso
// cuando pertenecen a diferentes obras/Excel. numeric:true compara 9 < 10.
const trackingOrderRefCollator = new Intl.Collator("es", {numeric:true,sensitivity:"base"});
export function sortTrackingOrders(items, orderBy="oldest") {
  return items.sort((a,b)=>{
    const diff=String(a.order_date||"").localeCompare(String(b.order_date||"")) ||
      trackingOrderRefCollator.compare(String(a.order_reference||""),String(b.order_reference||"")) ||
      String(a.source_id||"").localeCompare(String(b.source_id||"")) ||
      Number(a.source_row||0)-Number(b.source_row||0) ||
      Number(a.id||0)-Number(b.id||0);
    return orderBy==="newest" ? -diff : diff;
  });
}

export function initTracking({client,escapeHtml,canManageSources=()=>false}) {
  const root = document.getElementById("trackingWorkspace");
  const dateFrom = document.getElementById("trackingFrom");
  const dateTo = document.getElementById("trackingTo");
  const period = document.getElementById("trackingPeriod");
  const supplier = document.getElementById("trackingSupplier");
  const state = document.getElementById("trackingState");
  const search = document.getElementById("trackingSearch");
  const status = document.getElementById("trackingStatus");
  const stats = document.getElementById("trackingStats");
  const list = document.getElementById("trackingResults");
  const source = document.getElementById("trackingSource");
  const refresh = document.getElementById("trackingRefresh");
  const manualRefresh = document.getElementById("trackingManualRefresh");
  const manualStatus = document.getElementById("trackingManualStatus");
  const exportButton = document.getElementById("trackingExport");
  const exportStatus = document.getElementById("trackingExportStatus");
  const alertDays = document.getElementById("trackingAlertDays");
  const sort = document.getElementById("trackingSort");
  const project = document.getElementById("trackingProject");
  const viewButtons=[...root.querySelectorAll("[data-tracking-view]")];
  let viewMode="queue";
  let catalog=[],folders=[],syncSettings=null,syncHistory=[],legacyReviews=[],newWorkRequests=[],manualQueue=[];
  let orders = [], decisions = new Map(), sources = [], loaded = false, busy = false, generation = 0;
  const fmt = (value) => value == null ? "—" : new Intl.NumberFormat("es-ES",{maximumFractionDigits:3}).format(Number(value));
  const iso = (d) => [d.getFullYear(),String(d.getMonth()+1).padStart(2,"0"),String(d.getDate()).padStart(2,"0")].join("-");
  const today = () => iso(new Date());
  const shift = (days) => {const d=new Date(); d.setDate(d.getDate()+days); return iso(d);};
  const pretty = (s) => /^\d{4}-\d\d-\d\d$/.test(s || "") ? s.slice(8,10)+"/"+s.slice(5,7)+"/"+s.slice(0,4) : "—";
  const age = (s) => Math.max(0,Math.floor((new Date(today()+"T12:00:00")-new Date(s+"T12:00:00"))/86400000));
  function setPeriod(v) {
    if(v==="7") dateFrom.value=shift(-6);
    else if(v==="30") dateFrom.value=shift(-29);
    else if(v==="90") dateFrom.value=shift(-89);
    if(v!=="custom") dateTo.value=today();
  }
  setPeriod("30");
  function lineSummary(line) {
    const parsed=interpretTrackingObservation(line.observations,line.requested_qty);
    const req=line.requested_qty==null ? "—" : fmt(line.requested_qty);
    const received=trackingLineDelivered(line);
    let note=received?"Recibido":"Pendiente de entrega";
    if(!received && parsed.kind==="probable") note="Anotadas "+fmt(parsed.received)+" · Posible resto "+fmt(Math.max(0,Number(line.requested_qty)-parsed.received))+" (revisar)";
    if(!received && parsed.kind==="review") note="Observación libre: revisar";
    // Las marcas técnicas originales permanecen en los datos, no en las tarjetas.
    return '<tr class="'+(received?"tracking-row-received":"tracking-row-pending")+'"><td><span class="tracking-ref">'+escapeHtml(line.reference || "—")+'</span><small>'+escapeHtml(line.description || "—")+'</small></td>'+
      '<td>'+escapeHtml(req)+'</td><td>'+escapeHtml(note)+'</td><td>'+escapeHtml(line.albaran || "—")+'</td>'+
      '<td>'+escapeHtml(line.observations || "—")+'</td></tr>';
  }
  function pendingPreview(lines) {
    if(!lines.length)return "";
    const shown=lines.slice(0,4);
    return '<div class="tracking-pending-materials"><strong>Material pendiente de entrega</strong>'+
      shown.map(line=>{
        const hint=interpretTrackingObservation(line.observations,line.requested_qty);
        const quantity=hint.kind==="probable" ? 'Posible resto '+fmt(Math.max(0,Number(line.requested_qty)-hint.received))+
          ' de '+fmt(line.requested_qty) : fmt(line.requested_qty)+' solicitadas';
        return '<div class="tracking-pending-item"><span class="tracking-pending-ref">'+escapeHtml(line.reference||"Sin referencia")+'</span>'+
          '<span class="tracking-pending-description">'+escapeHtml(line.description||"Material sin descripción")+'</span>'+
          '<span class="tracking-pending-qty">'+escapeHtml(quantity)+'</span></div>';
      }).join("")+
      (lines.length>shown.length?'<div class="tracking-pending-more">Y '+(lines.length-shown.length)+' materiales pendientes más · despliega el detalle</div>':"")+'</div>';
  }

  async function readPages(queryFactory, limit=12000) {
    const all=[], size=800;
    for(let off=0;off<limit;off+=size) {
      const response=await queryFactory(off,size);
      if(response.error) throw response.error;
      const data=response.data || []; all.push(...data);
      if(data.length<size) return all;
    }
    throw new Error("El periodo supera el limite de seguridad. Reduce las fechas.");
  }
  async function load() {
    if(busy) return;
    if(!dateFrom.value || !dateTo.value || dateFrom.value>dateTo.value) {
      status.textContent="Selecciona un rango de fechas valido.";return;
    }
    busy=true; refresh.disabled=true;manualRefresh.disabled=true;exportButton.disabled=true;
    exportStatus.textContent="";status.textContent="Consultando pedidos autorizados…";
    const request=++generation;
    try {
      const [src,cat,folderResults,settings,history,reviewResults,workRequests,refreshQueue]=await Promise.all([
        client.from("tracking_sources").select("id,display_name,drive_url,synced_at,modified_at_source,sync_mode").order("display_name"),
        client.from("tracking_drive_catalog").select("file_id,folder_id,source_title,status,reason,drive_modified_at,last_imported_at,automatic_import_enabled,validation_status,validation_error").order("source_title").limit(1000),
        client.from("tracking_drive_folders").select("folder_id,folder_label,classification").limit(1000),
        client.from("tracking_sync_settings").select("requested_interval_minutes,automatic_sync_enabled,auth_setup").eq("id",1).maybeSingle(),
        client.from("tracking_sync_runs").select("source_id,state,finished_at,started_at,message,change_summary").order("started_at",{ascending:false}).limit(250),
        client.from("tracking_legacy_review").select("source_id,source_row,order_reference,order_date,reason,issues_json,review_status")
          .eq("review_status","pending").order("order_date",{ascending:false}).limit(100),
        client.from("tracking_new_work_requests").select("id,work_name,file_id,status,requested_at,review_note")
          .order("requested_at",{ascending:false}).limit(50),
        client.from("tracking_manual_refresh_queue").select("source_id,requested_at,processed_at,status,message")
          .order("requested_at",{ascending:false}).limit(100)
      ]);
      if(src.error||cat.error||folderResults.error||settings.error||history.error||reviewResults.error||workRequests.error||refreshQueue.error)
        throw (src.error||cat.error||folderResults.error||settings.error||history.error||reviewResults.error||workRequests.error||refreshQueue.error);
      sources=src.data || [];
      catalog=cat.data || [];
      folders=folderResults.data || [];
      syncSettings=settings.data || null;
      syncHistory=history.data || [];
      legacyReviews=reviewResults.data || [];
      newWorkRequests=workRequests.data || [];
      manualQueue=refreshQueue.data || [];
      const queued=manualQueue.filter(x=>x.status==="pending").length;
      const running=manualQueue.filter(x=>x.status==="running").length;
      const recently=manualQueue.filter(x=>Date.now()-new Date(x.requested_at).getTime()<30*60000);
      if(queued||running)manualStatus.textContent=
        "Actualización desde Drive: "+queued+" obra(s) en cola y "+running+
        " comprobándose. Pulsa «Actualizar vista» para ver el progreso.";
      else if(recently.length)manualStatus.textContent=
        "Última solicitud manual: "+recently.filter(x=>x.status==="done").length+
        " comprobaciones correctas y "+recently.filter(x=>x.status==="error").length+
        " para revisar.";
      else manualStatus.textContent="";
      if(!sources.length) {orders=[];decisions.clear();loaded=true;render();status.textContent="No hay fuentes importadas para este usuario.";return;}
      const rows=await readPages((off,size)=>client.from("tracking_orders")
        .select("id,source_id,source_row,order_reference,order_date,supplier,responsible,delivery_location,drive_finalized,reception_date")
        .gte("order_date",dateFrom.value).lte("order_date",dateTo.value)
        .order("order_date",{ascending:false}).order("id",{ascending:false}).range(off,off+size-1));
      const ids=rows.map(x=>x.id);
      const lines=[],events=[];
      for(let i=0;i<ids.length;i+=150) {
        const group=ids.slice(i,i+150);
        const lineList=await readPages((off,size)=>client.from("tracking_lines")
          .select("id,order_id,source_row,reference,description,requested_qty,albaran,observations,source_green,source_si,drive_line_finalized")
          .in("order_id",group).order("source_row").range(off,off+size-1));
        const eventList=await readPages((off,size)=>client.from("tracking_decisions")
          .select("id,order_id,decision,reason,created_at")
          .in("order_id",group).order("created_at",{ascending:false}).order("id",{ascending:false}).range(off,off+size-1));
        lines.push(...lineList);events.push(...eventList);
      }
      if(request!==generation)return;
      const lineMap=new Map();
      for(const row of lines){if(!lineMap.has(row.order_id))lineMap.set(row.order_id,[]);lineMap.get(row.order_id).push(row);}
      orders=rows.map(row=>({...row,lines:lineMap.get(row.id)||[]}));
      decisions=new Map();
      // Devolver primero las decisiones mas recientes, sin perder el historial.
      for(const d of events.sort((a,b)=>b.created_at.localeCompare(a.created_at)||b.id-a.id))
        if(!decisions.has(d.order_id))decisions.set(d.order_id,d);
      loaded=true;
      updateSuppliers();updateProjects();render();
      const connected=catalog.filter(c=>c.status==="approved" && c.automatic_import_enabled).length;
      status.textContent=orders.length+" pedidos del período seleccionado.";
    } catch(e) {
      console.error("Seguimiento:",e);
      loaded=false;
      status.textContent="No se pudieron recuperar los pedidos. Comprueba tu sesion y la conexion.";
    } finally {busy=false;refresh.disabled=false;manualRefresh.disabled=false;
      if(loaded)render(); else exportButton.disabled=true;
    }
  }
  function updateSuppliers() {
    const old=supplier.value;
    const values=[...new Set(orders.map(x=>x.supplier).filter(Boolean))].sort((a,b)=>a.localeCompare(b,"es"));
    supplier.replaceChildren();
    const all=new Option("Todos los almacenes","");supplier.add(all);
    for(const s of values)supplier.add(new Option(s,s));
    supplier.value=values.includes(old)?old:"";
  }
  function folderName(id) {
    const origin=catalog.find(c=>c.file_id===id);
    if(!origin)return sources.find(s=>s.id===id)?.display_name || "Obra no identificada";
    return folders.find(f=>f.folder_id===origin.folder_id)?.folder_label || origin.source_title;
  }
  function updateProjects() {
    const before=project.value;
    // El selector muestra TODAS las obras inventariadas, aunque no tengan pedidos
    // en el período consultado o su Excel siga en cuarentena.
    const ids=[...new Set(catalog.map(c=>c.file_id).filter(Boolean))];
    project.replaceChildren(new Option("Todas las obras ("+ids.length+")",""));
    for(const id of ids.sort((a,b)=>folderName(a).localeCompare(folderName(b),"es"))) {
      const record=catalog.find(c=>c.file_id===id);
      const suffix=record?.status!=="approved"?" · Pendiente de incorporar":"";
      project.add(new Option(folderName(id)+suffix,id));
    }
    project.value=ids.includes(before)?before:"";
  }
  function syncWarnings(onlySourceId="") {
    // Usar el último resultado POR LIBRO, no sólo el último cron global.
    const lastBySource=new Map();
    for(const run of syncHistory) {
      if(run.source_id && !lastBySource.has(run.source_id))lastBySource.set(run.source_id,run);
    }
    const troubled=[...lastBySource].filter(([id,run])=>
      (!onlySourceId||onlySourceId===id) && (run.state==="partial"||run.state==="error"));
    if(!troubled.length)return "";
    const names=troubled.slice(0,5).map(([id,run])=>
      folderName(id)+(run.state==="partial"?" (parcial)":" (error)"));
    const suffix=troubled.length>5?" y "+(troubled.length-5)+" más":"";
    return '<div class="tracking-sync-warning" role="status"><strong>Atención: '+troubled.length+
      ' libro(s) con sincronización incompleta.</strong> Sus pendientes pueden no reflejar todos los cambios de Drive. '+
      escapeHtml(names.join(" · ")+suffix)+'. Consulta Fuentes Drive para revisar las incidencias.</div>';
  }
  function formatDriveIssue(d) {
    return [d.order_reference?"Pedido "+d.order_reference:"Pedido sin referencia",
      d.cell?"Celda "+d.cell:d.row?"Fila "+d.row:"",
      d.field||"", "Antes: "+(d.previous||"—"),"Drive: "+(d.current||"—"),d.reason||""].filter(Boolean).join(" · ");
  }
  function formatValidationIssue(d) {
    return ["Pedido "+(d.order_reference||"sin referencia"),d.cell?"Celda "+d.cell:"",
      d.field||"Fecha de pedido","Valor en Drive: "+(d.current||"(vacío)"),d.reason||"",
      d.suggested_value?"Posible corrección: "+d.suggested_value+" · "+d.suggestion_source+" (confirmar en el Excel)":"Comprueba la fecha real del pedido"].filter(Boolean).join(" · ");
  }
  function driveReviewUrl(id) {
    return /^[A-Za-z0-9_-]{10,}$/.test(String(id||""))?"https://drive.google.com/open?id="+encodeURIComponent(id):"";
  }
  function appendDriveReviewLink(node,id) {
    const url=driveReviewUrl(id);if(!url)return;
    const link=document.createElement("a");link.href=url;link.target="_blank";link.rel="noopener noreferrer";
    link.textContent="Abrir Excel original";node.append(document.createTextNode(" · "),link);
  }
  function renderSources() {
    const counts={
      approved:catalog.filter(x=>x.status==="approved").length,
      candidate:catalog.filter(x=>x.status==="candidate").length,
      review:catalog.filter(x=>x.status==="review").length,
      excluded:folders.filter(x=>x.classification==="excluded"||x.classification==="archive").length,
      automatic:catalog.filter(x=>x.status==="approved"&&x.automatic_import_enabled).length,
      blocked:catalog.filter(x=>x.status==="candidate"&&(x.validation_status==="incompatible"||x.validation_status==="permission_missing")).length
    };
    const scheduled=Boolean(syncSettings?.automatic_sync_enabled && syncSettings?.auth_setup==="validated");
    const latest=syncHistory[0];
    const lastDate=latest?.finished_at?new Date(latest.finished_at).toLocaleString("es-ES"):"Sin ejecuciones todavía";
    // Presentación en español; el estado interno "skipped" se conserva intacto.
    const syncStatusLabel=latest?.state==="skipped"?"Sin cambios":latest?.state;
    const syncStatusDetail=latest?.state==="skipped"?"No es necesario actualizar":(latest?.message||"");
    const statusNote=latest?"Última ejecución: "+syncStatusLabel+" · "+lastDate+
      (syncStatusDetail?" · "+syncStatusDetail:""):"Sin ejecuciones todavía.";
    const headline='<section class="tracking-source-overview"><h3>Fuentes de pedidos de Drive</h3>'+
      '<p>'+counts.approved+' libros importados · '+counts.automatic+' en sincronización automática · '+
      newWorkRequests.filter(x=>x.status==="pending").length+' altas nuevas pendientes · '+
      counts.blocked+' fuentes bloqueadas por validación · '+counts.review+' por revisar</p>'+
      '<div class="tracking-sync-note '+(scheduled?"tracking-sync-on":"")+'">'+
      (scheduled?"Sincronización automática configurada cada ":"Sincronización horaria prevista (" )+
      escapeHtml(syncSettings?.requested_interval_minutes??60)+' minutos'+
      (scheduled?'.':syncSettings?.auth_setup==="validated"?
        '), Google autorizado; activación pendiente de validar el XLSX y sus diferencias.':
        '), pendiente de autorizar Google.')+
      '</div><p class="tracking-sync-status">'+escapeHtml(statusNote)+'</p><div class="tracking-drive-connect-actions">'+
      '<button type="button" class="tracking-refresh" id="trackingCheckGoogle" aria-label="Comprobar acceso de solo lectura a Google Drive">Comprobar conexión a Drive</button>'+
      '<button type="button" class="tracking-refresh" id="trackingPreviewGoogle" aria-label="Comparar cambios sin modificar pedidos">Comparar con Drive (prueba)</button>'+
      '<span id="trackingGoogleResult" role="status" aria-live="polite">No se ha comprobado la conexión técnica.</span>'+
      '</div></section>';
    const reviewHeader=legacyReviews.length?'<section class="tracking-legacy-review"><h3>Pedidos con datos por revisar ('+legacyReviews.length+')</h3>'+
      '<p>Estos pedidos están guardados aparte. No generan reclamaciones automáticas.</p>'+
      legacyReviews.map(r=>{
        const issue=Array.isArray(r.issues_json)?r.issues_json.find(x=>x.qty_raw):null;
        const original=issue?.qty_raw?' · Cantidad original: '+issue.qty_raw:'';
        return '<article class="tracking-legacy-review-item"><strong>'+escapeHtml(folderName(r.source_id))+
          ' · '+escapeHtml(r.order_reference||'Pedido sin referencia')+'</strong><span>'+
          escapeHtml(r.order_date?pretty(r.order_date):'Fecha por comprobar')+
          ' · Revisión necesaria'+escapeHtml(original)+'</span></article>';
      }).join('')+'</section>':"";
    const items=[...catalog].sort((a,b)=>{
      const ranks={approved:0,candidate:1,review:2,excluded:3};
      return (ranks[a.status]??9)-(ranks[b.status]??9)||
        folderName(a.file_id).localeCompare(folderName(b.file_id),"es");
    });
    const cards=items.map(x=>{
      const label=x.status==="approved"?(x.automatic_import_enabled?"Automático":"Importado"):
        x.validation_status==="permission_missing"?"Sin permiso":
        x.validation_status==="incompatible"?"Revisar formato":
        x.status==="candidate"?"Pendiente de validar":
        x.status==="review"?"Revisión manual":"Excluido";
      const date=x.last_imported_at?new Date(x.last_imported_at).toLocaleString("es-ES"):
        x.drive_modified_at?new Date(x.drive_modified_at).toLocaleDateString("es-ES"):"Sin fecha";
      const detail=x.status==="approved"?"Última copia: ":"Archivo modificado: ";
      const issue=x.validation_error?' · '+x.validation_error:'';
      const run=syncHistory.find(r=>r.source_id===x.file_id && ["partial","error","success","skipped"].includes(r.state));
      const blocked=run?.state==="partial"||run?.state==="error";
      const details=blocked&&Array.isArray(run?.change_summary?.review_details)?run.change_summary.review_details:[];
      const dates=Array.isArray(run?.change_summary?.date_details)?run.change_summary.date_details:[];
      const validation=blocked&&Array.isArray(run?.change_summary?.validation_details)?run.change_summary.validation_details:[];
      const detailLines=[...validation.map(formatValidationIssue),...details.map(formatDriveIssue),...dates.map(d=>formatDriveIssue(d))];
      const remainingValidation=Math.max(0,Number(run?.change_summary?.quarantined_orders||0)-validation.length);
      const reviewUrl=driveReviewUrl(x.file_id);
      const more=Math.max(0,Number(run?.change_summary?.review_total||0)-details.length);
      const syncDetail=(blocked||detailLines.length)?'<details class="tracking-source-issues" '+(blocked?'open':'')+'><summary>'+
        escapeHtml(blocked?"Incidencia de sincronización":"Cambios de fecha comprobados")+'</summary>'+
        (blocked?'<small>'+escapeHtml(run.message||"Revisión necesaria")+'</small>':'')+
        detailLines.map(line=>'<small>'+escapeHtml(line)+'</small>').join('')+
        (more?'<small>'+more+' diferencias adicionales; utiliza la comparación de esta obra.</small>':'')+
        (remainingValidation?'<small>'+remainingValidation+' pedidos aislados adicionales.</small>':'')+
         (blocked&&!details.length&&!validation.length?'<small>Sin detalle disponible en esta ejecución; selecciona la obra y pulsa Comparar con Drive (prueba).</small>':'')+
         (blocked&&reviewUrl?'<small><a target="_blank" rel="noopener noreferrer" href="'+escapeHtml(reviewUrl)+'">Abrir Excel original</a> · Corrige el dato en Drive y vuelve a comparar.</small>':'')+'</details>':'';
      return '<article class="tracking-source-item"><div><strong>'+escapeHtml(folderName(x.file_id))+
        '</strong><small>'+escapeHtml(x.source_title)+' · '+escapeHtml(detail)+escapeHtml(date)+escapeHtml(issue)+'</small>'+syncDetail+'</div>'+
        '<span class="tracking-source-state tracking-source-state-'+escapeHtml(x.status)+'">'+escapeHtml(blocked?"Revisar sincronización":label)+'</span></article>';
    }).join("");
    const pendingWork=newWorkRequests.filter(x=>x.status==="pending").length;
    const registerWork=canManageSources()?'<details class="tracking-register-work">'+
      '<summary> <span>+ Registrar nueva obra</span><small>Introduce el enlace de su Excel; la importación necesita validación</small></summary>'+
      '<div class="tracking-register-work-body"><div class="tracking-register-grid">'+
      '<label>Nombre de la obra<input id="trackingNewWorkName" type="text" maxlength="120" placeholder="Ej.: NUEVA OBRA · GETAFE"></label>'+
      '<label>Enlace privado del Excel XLSX en Google Drive<input id="trackingNewWorkUrl" type="url" placeholder="https://drive.google.com/file/d/…/view"></label></div>'+
      '<div class="tracking-register-footer"><p>Comparte el XLSX como Lector con <strong>prosoel-pedidos-reader@prosoel-pedidos.iam.gserviceaccount.com</strong>. '+
      'Registrar no importa pedidos ni activa reclamaciones. Revisaremos la estructura antes de conectarlo.</p>'+
      '<button type="button" class="tracking-refresh tracking-refresh-primary" id="trackingRegisterWork">Registrar obra</button></div>'+
      '<span id="trackingRegisterResult" role="status" aria-live="polite"></span></div></details>':"";
    const requestsBlock=canManageSources()&&newWorkRequests.length?'<div class="tracking-request-list"><h4>Obras solicitadas ('+
      newWorkRequests.length+' · '+pendingWork+' pendientes)</h4>'+
      newWorkRequests.slice(0,20).map(x=>'<div class="tracking-request-row"><strong>'+escapeHtml(x.work_name)+
      '</strong><span>'+escapeHtml(x.status==="pending"?"Pendiente de validar":x.status==="reviewed"?"Revisada":"No incorporada")+
      '</span></div>').join("")+'</div>':"";
    list.innerHTML=headline+syncWarnings()+registerWork+requestsBlock+reviewHeader+'<div class="tracking-source-list">'+cards+'</div>';
    document.getElementById("trackingVisible").textContent=items.length+" libros identificados";
  }
  // Una sola selección para las tarjetas y el Excel: mismos filtros, misma ordenación.
  function visibleTrackingOrders(current) {
    const q=search.value.trim().toLocaleLowerCase("es");
    const visible=current.filter(o=>{
      if(supplier.value && o.supplier!==supplier.value)return false;
      if(project.value && o.source_id!==project.value)return false;
      if(state.value==="open" && o._state!=="open")return false;
      if(state.value==="due" && (o._state!=="open"||age(o.order_date)<Number(alertDays.value||7)))return false;
      if(state.value==="closed" && o._state==="open")return false;
      if(state.value==="review" && (o._state!=="open"||!o.lines.some(l=>!trackingLineDelivered(l) && (l.source_green && !l.source_si || interpretTrackingObservation(l.observations,l.requested_qty).kind==="review"))))return false;
      return !q||[o.order_reference,folderName(o.source_id),o.supplier,o.responsible,...o.lines.flatMap(l=>[l.reference,l.description])].some(v=>String(v||"").toLocaleLowerCase("es").includes(q));
    });
    return sortTrackingOrders(visible,sort.value);
  }
  function currentTrackingOrders() {
    return orders.filter(o=>!project.value || o.source_id===project.value)
      .map(o=>({...o,_state:trackingEffectiveState(o,decisions.get(o.id))}));
  }
  function setExportAvailability(visible) {
    const shown=visible.slice(0,300);
    const pending=shown.filter(o=>o._state==="open")
      .reduce((n,o)=>n+o.lines.filter(line=>!trackingLineDelivered(line)).length,0);
    exportButton.disabled=busy||viewMode!=="queue"||!pending;
    exportButton.title=!pending?"No hay materiales pendientes entre los pedidos mostrados":
      "Descarga solo los pedidos filtrados y mostrados (máximo 300), separados por proveedor.";
  }
  function render() {
    if(!loaded)return;
    const current=currentTrackingOrders();
    const open=current.filter(o=>o._state==="open");
    const eligible=open.filter(o=>age(o.order_date)>=Number(alertDays.value||7));
    const review=open.filter(o=>o.lines.some(l=>!trackingLineDelivered(l) && (l.source_green && !l.source_si || interpretTrackingObservation(l.observations,l.requested_qty).kind==="review")));
    const distinctWorks=new Set(open.map(o=>o.source_id)).size;
    stats.innerHTML=
      '<div class="tracking-metric"><span>Pedidos del periodo</span><strong>'+current.length+'</strong></div>'+
      '<div class="tracking-metric"><span>Sin finalizar</span><strong>'+open.length+'</strong></div>'+
      '<div class="tracking-metric tracking-metric-accent"><span>Superan plazo · '+escapeHtml(alertDays.value||"7")+' dias</span><strong>'+eligible.length+'</strong></div>'+
      '<div class="tracking-metric"><span>Obras con pendientes</span><strong>'+distinctWorks+'</strong></div>'+
      '<div class="tracking-metric"><span>Observaciones para revisar</span><strong>'+review.length+'</strong></div>';
    const first=sources[0];
    const last=first?.synced_at ? new Date(first.synced_at).toLocaleString("es-ES") : "—";
    source.textContent=sources.length+" fuentes importadas · "+catalog.filter(c=>c.status==="approved"&&c.automatic_import_enabled).length+
      " en actualización automática · "+catalog.filter(c=>c.status==="candidate").length+" sin incorporar · última copia: "+last+
      (syncSettings?.automatic_sync_enabled?" · Sincronización horaria activa para fuentes autorizadas":" · Sincronización automática pendiente");
    if(viewMode==="sources") {exportButton.disabled=true;renderSources();return;}
    const visible=visibleTrackingOrders(current);
    setExportAvailability(visible);
    document.getElementById("trackingVisible").textContent=visible.length+" de "+current.length+" pedidos";
    if(!visible.length) {
      const selected=catalog.find(c=>c.file_id===project.value);
      const noOrders=current.length===0 && Boolean(project.value);
      const message=noOrders && selected?.status!=="approved"?
        "Esta obra está registrada, pero su Excel está pendiente de incorporar. Todavía no genera reclamaciones.":
        noOrders?"Esta obra está registrada, pero no tiene pedidos dentro de las fechas seleccionadas. Prueba a ampliar el rango.":
        "No hay pedidos que coincidan con los filtros elegidos.";
      list.innerHTML='<div class="tracking-empty">'+escapeHtml(message)+'</div>';
      return;
    }
    const renderCard=(o)=>{
      const closed=o._state!=="open", manual=o._state==="closed_manual", n=age(o.order_date);
      const pending=o.lines.filter(line=>!trackingLineDelivered(line));
      const delivered=o.lines.filter(line=>trackingLineDelivered(line));
      const badge=closed?(manual?"Finalizado manualmente":"Finalizado"):
        (delivered.length ? "Entrega parcial" : n>=Number(alertDays.value||7)?"Revisar plazo":"Pendiente");
      const cls=closed?"is-closed":n>=Number(alertDays.value||7)?"is-alert":"is-open";
      const decision=decisions.get(o.id);
      const linesToShow=closed?o.lines:pending;
      const table='<div class="tracking-table-wrap"><table><thead><tr><th>Referencia y concepto</th><th>Solicitado</th><th>Estado / cantidad</th><th>Albarán</th><th>Observaciones originales</th></tr></thead>'+
        '<tbody>'+linesToShow.map(lineSummary).join("")+'</tbody></table></div>';
      const deliveredDetail=!closed && delivered.length?
        '<details class="tracking-details tracking-received-details"><summary>Ver '+delivered.length+' materiales ya recibidos</summary>'+
        '<div class="tracking-table-wrap"><table><thead><tr><th>Referencia y concepto</th><th>Solicitado</th><th>Estado</th><th>Albarán</th><th>Observaciones</th></tr></thead><tbody>'+
        delivered.map(lineSummary).join("")+'</tbody></table></div></details>':"";
      return '<article class="tracking-order '+cls+'"><div class="tracking-order-head"><div><div class="tracking-order-ref">'+escapeHtml(o.order_reference)+
        '<span class="tracking-badge">'+escapeHtml(badge)+'</span></div>'+
        '<div class="tracking-order-work"><span class="tracking-work-label">Obra</span><strong>'+escapeHtml(folderName(o.source_id))+'</strong></div>'+
        '<div class="tracking-order-meta">'+escapeHtml(o.supplier||"Sin proveedor")+' · '+escapeHtml(pretty(o.order_date))+' · '+n+' días · <strong>'+
        pending.length+' pendientes</strong> / '+delivered.length+' recibidos</div></div>'+
        '<button type="button" class="tracking-action" data-action="'+(closed?"reopen":"close")+'" data-order-id="'+o.id+'"'+
        (o.drive_finalized?' disabled title="Este pedido ya está finalizado"':'')+'>'+
        (closed?"Reabrir":"Marcar finalizado")+'</button></div>'+
        (!closed?pendingPreview(pending):"")+
        (decision?'<div class="tracking-order-note">Última decisión manual: '+escapeHtml(decision.decision==="closed"?"Cierre":"Reapertura")+
          ' · '+escapeHtml(pretty(String(decision.created_at).slice(0,10)))+' · '+escapeHtml(decision.reason)+'</div>':"")+
        '<details class="tracking-details"><summary>'+(closed?"Ver todos los materiales recibidos":"Consultar detalle de los "+pending.length+" materiales pendientes")+
        '</summary>'+table+'</details>'+deliveredDetail+'</article>';
    };
    const shown=visible.slice(0,300);
    const overflow=visible.length>300?'<p class="tracking-empty">Mostrando los 300 primeros. Acota el rango para ver más.</p>':"";
    list.innerHTML=syncWarnings(project.value)+shown.map(renderCard).join("")+overflow;
  }
  exportButton.addEventListener("click",async()=>{
    if(busy||!loaded||viewMode!=="queue")return;
    const visible=visibleTrackingOrders(currentTrackingOrders());
    // El botón exporta exactamente las tarjetas mostradas: nunca las 301+ ocultas.
    const shown=visible.slice(0,300);
    const groups=buildTrackingClaimGroups(shown,{
      isDelivered:trackingLineDelivered,interpretObservation:interpretTrackingObservation,
      workName:folderName,prettyDate:pretty
    });
    if(!groups.length){exportStatus.textContent="No hay materiales pendientes para exportar.";return;}
    exportButton.disabled=true;
    exportStatus.textContent="Preparando Excel de los pedidos filtrados…";
    try{
      const summary=await downloadTrackingClaimsXlsx(groups,{
        from:pretty(dateFrom.value),to:pretty(dateTo.value),generatedAt:pretty(today()),supplier:supplier.value
      });
      exportStatus.textContent=summary.lineCount+" materiales de "+summary.orderCount+
        " pedidos, separados en "+summary.supplierCount+" proveedor(es). "+
        (visible.length>300?"Solo los primeros 300 pedidos mostrados. Acota los filtros para incluir otros. ":"")+
        "Revisa las cantidades parciales antes de enviar por correo.";
    }catch(error){
      console.error("Excel reclamaciones:",error);
      exportStatus.textContent="No se pudo generar el Excel. Comprueba la conexión e inténtalo de nuevo.";
    }finally{setExportAvailability(visibleTrackingOrders(currentTrackingOrders()));}
  });
  period.addEventListener("change",()=>{setPeriod(period.value);if(period.value!=="custom")load();});
  [dateFrom,dateTo].forEach(el=>el.addEventListener("change",()=>{period.value="custom";load();}));
  [supplier,state,alertDays,sort,project].forEach(el=>el.addEventListener("change",render));
  for(const button of viewButtons) button.addEventListener("click",()=>{
    viewMode=button.dataset.trackingView;
    for(const b of viewButtons){
      const active=b===button;
      b.classList.toggle("is-active",active);
      b.setAttribute("aria-pressed",String(active));
    }
    render();
  });
  // Comprobar Google a través del servidor: el navegador nunca ve la clave privada.
  list.addEventListener("click",async event=>{
    const button=event.target.closest("#trackingCheckGoogle");
    if(!button)return;
    const result=list.querySelector("#trackingGoogleResult");
    button.disabled=true;
    result.textContent="Comprobando acceso privado…";
    try {
      const {data,error}=await client.functions.invoke("drive-connection-check",{body:{probe:true}});
      if(error) {
        result.textContent="No se pudo consultar el verificador. Comprueba tu sesión e inténtalo de nuevo.";
        return;
      }
      const states={
        connected:"Conexión verificada: la cuenta técnica puede leer Drive. Las obras autorizadas se sincronizan según su programación.",
        pending_credentials:"Pendiente de configurar la clave de la cuenta de servicio en Supabase.",
        permission_missing:"La cuenta de servicio todavía no tiene acceso de lectura al Excel aprobado.",
        google_auth_failed:"Google no ha aceptado la clave de servicio. Comprueba credenciales y Drive API.",
        download_not_allowed:"Acceso de lectura detectado, pero falta permiso para descargar el Excel.",
      };
      result.textContent=states[data?.state]||String(data?.message||"No se completó la comprobación.");
    } catch {
      result.textContent="Error de conexión con el verificador. No se ha modificado ningún archivo.";
    } finally {button.disabled=false;}
  });
  list.addEventListener("click",async event=>{
    const button=event.target.closest("#trackingPreviewGoogle");
    if(!button)return;
    const result=list.querySelector("#trackingGoogleResult");
    if(!result)return;
    button.disabled=true;
    result.textContent="Leyendo el XLSX original y comparando materiales…";
    try {
      const selectedSource=project.value||sources[0]?.id;
      const {data,error}=await client.functions.invoke("drive-sync-preview",{body:{mode:"dry_run",source_id:selectedSource}});
      if(error) {
        let details;
        try {details=await error.context?.json?.();}catch {}
        const label=String(details?.reason||details?.message||"No se ha podido completar la lectura.").slice(0,160);
        result.textContent="Comparación no disponible: "+label+" No se ha modificado ningún pedido.";
        appendDriveReviewLink(result,selectedSource);
        return;
      }
      if(data?.summary && data?.diff?.counts){
        const c=data.diff.counts, n=data.summary;
        const totalChanges=Object.values(c).reduce((a,b)=>a+Number(b||0),0);
        result.textContent=
          (data.source||"Obra")+" · Drive: "+n.orders+" pedidos / "+n.lines+" materiales; "+
          n.completed+" completos, "+n.partial+" parciales, "+
          n.received+" líneas recibidas. "+
          "Diferencias detectadas: "+totalChanges+
          (data.baseline_matched?" · Coincide el número de pedidos y materiales.":" · Hay diferencias de cantidad de filas.")+
          (data.diff.requires_review?" · Revisión estructural necesaria.":"")+
          " No se ha aplicado ningún cambio.";
        const details=[...(data.diff.review_details||[]),...(data.diff.date_details||[])];
        if(details.length)result.textContent+=" · "+details.map(formatDriveIssue).join(" | ");
        const validation=data.validation_details||[];
        if(n.quarantined_orders){
          result.textContent+=" · "+n.quarantined_orders+" pedido(s) aislados ("+n.quarantined_lines+" materiales). Los totales anteriores excluyen esos pedidos; se conservan los datos previamente importados.";
          if(validation.length)result.textContent+=" · "+validation.map(formatValidationIssue).join(" | ");
          if(n.quarantined_orders>validation.length)result.textContent+=" · Hay más incidencias en este libro.";
          appendDriveReviewLink(result,selectedSource);
        }
      } else {
        result.textContent=String(data?.message||"La comparación requiere revisión.");
      }
    } catch {
      result.textContent="No se pudo comparar. No se ha modificado ningún dato.";
    } finally {button.disabled=false;}
  });
  // Alta supervisada: no concede permisos de Google ni aprueba la importación.
  list.addEventListener("click",async event=>{
    const button=event.target.closest("#trackingRegisterWork");
    if(!button||!canManageSources())return;
    const result=list.querySelector("#trackingRegisterResult");
    const workName=String(list.querySelector("#trackingNewWorkName")?.value||"").trim();
    const rawUrl=String(list.querySelector("#trackingNewWorkUrl")?.value||"").trim();
    if(workName.length<4||workName.length>120){result.textContent="Introduce un nombre de obra de 4 a 120 caracteres.";return;}
    let fileId=null;
    try {
      const url=new URL(rawUrl);
      const validHost=url.hostname==="docs.google.com"||url.hostname==="drive.google.com";
      const validPath=url.hostname==="docs.google.com"?
        url.pathname.match(new RegExp("^/spreadsheets/d/([A-Za-z0-9_-]{16,128})(?:/|$)")):
        url.pathname.match(new RegExp("^/file/d/([A-Za-z0-9_-]{16,128})(?:/|$)"));
      if(url.protocol!=="https:"||!validHost||!validPath)throw new Error("invalid");
      fileId=validPath[1];
    } catch {
      result.textContent="Utiliza el enlace completo a un Excel de Google Drive, no a una carpeta.";
      return;
    }
    if(catalog.some(c=>c.file_id===fileId)||newWorkRequests.some(x=>x.file_id===fileId)){
      result.textContent="Este Excel ya está registrado o pendiente de revisión.";
      return;
    }
    button.disabled=true;result.textContent="Registrando solicitud privada…";
    try{
      const {error}=await client.from("tracking_new_work_requests")
        .insert({work_name:workName,drive_url:rawUrl,file_id:fileId});
      if(error){
        result.textContent=error.code==="23505"?"Este Excel ya se había solicitado.":"No se pudo registrar la obra. Comprueba tu sesión.";
        return;
      }
      await load();
      manualStatus.textContent="Nueva obra registrada: "+workName+". Pendiente de validar; no genera reclamaciones.";
    }catch{
      result.textContent="No se pudo registrar la obra.";
    }finally{button.disabled=false;}
  });
  // Actualización real de Drive: la cola privada procesa cada archivo en orden.
  manualRefresh.addEventListener("click",async()=>{
    if(busy)return;
    const selected=project.value||null;
    const target=selected?folderName(selected):"todas las obras aprobadas";
    if(!selected&&!window.confirm("¿Solicitar la actualización de todas las obras aprobadas? Se revisarán progresivamente, sin descargas simultáneas."))return;
    manualRefresh.disabled=true;
    manualStatus.textContent="Registrando actualización de "+target+"…";
    try{
      const {data,error}=await client.rpc("tracking_request_manual_refresh",{p_file_id:selected});
      if(error){manualStatus.textContent="No se pudo solicitar la actualización. Comprueba la obra y tu sesión.";return;}
      const queued=Number(data?.queued||0);
      manualStatus.textContent=queued>0
        ? "Actualización solicitada para "+queued+" obra(s). Se comprobarán progresivamente desde Drive. Pulsa «Actualizar vista» para consultar los resultados."
        : "La obra ya tiene una comprobación pendiente o reciente; no se ha duplicado.";
    }catch{manualStatus.textContent="No se pudo solicitar la actualización."}
    finally{manualRefresh.disabled=false;}
  });
  search.addEventListener("input",render);
  refresh.addEventListener("click",load);
  list.addEventListener("click",async event=>{
    const btn=event.target.closest("button[data-action]");
    if(!btn || busy)return;
    const order=orders.find(x=>x.id===Number(btn.dataset.orderId));
    if(!order||order.drive_finalized)return;
    const closing=btn.dataset.action==="close";
    const msg=closing?"Marcar "+order.order_reference+" como FINALIZADO solo en PROSOEL Costes?":"Reabrir "+order.order_reference+" en PROSOEL Costes?";
    if(!window.confirm(msg+"\nEl Excel de Drive no cambiara."))return;
    const reason=window.prompt("Motivo obligatorio (minimo 4 caracteres):",closing?"Comprobado por Sergio":"Reapertura tras revision");
    if(reason===null)return;
    if(reason.trim().length<4||reason.trim().length>500){window.alert("El motivo debe tener entre 4 y 500 caracteres.");return;}
    btn.disabled=true;
    const response=await client.from("tracking_decisions").insert({order_id:order.id,decision:closing?"closed":"reopened",reason:reason.trim()});
    if(response.error){console.error(response.error);window.alert("No se pudo guardar la decision. No se ha modificado Drive.");btn.disabled=false;return;}
    status.textContent="Decision registrada con auditoria. Drive permanece intacto.";
    await load();
  });
  return {open(){if(!loaded)load();else render();},reset(){++generation;orders=[];decisions.clear();sources=[];catalog=[];folders=[];syncSettings=null;syncHistory=[];legacyReviews=[];newWorkRequests=[];manualQueue=[];loaded=false;viewMode="queue";manualStatus.textContent="";exportStatus.textContent="";exportButton.disabled=true;for(const b of viewButtons){const active=b.dataset.trackingView==="queue";b.classList.toggle("is-active",active);b.setAttribute("aria-pressed",String(active));}list.replaceChildren();stats.replaceChildren();source.textContent="";status.textContent="Selecciona un periodo para consultar pedidos.";setPeriod("30");period.value="30";}};
}
