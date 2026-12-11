// Fuente: PROSOEL_Tabla_Unifilares_10A_250A(1).xlsx, Tabla PROSOEL, filas 7–20, revisión 13/11/2026.
// [In, tipo mono, sección mono, tubo mono, tipo tri, sección tri, tubo tri].
const H="H07Z1-K (AS)", R="RZ1-K (AS)";
export const REFERENCES=Object.freeze([
 [10,H,"3×1,5 mm²",16,H,"5×1,5 mm²",20],
 [16,H,"3×2,5 mm²",20,H,"5×2,5 mm²",20],
 [20,H,"3×4 mm²",20,H,"5×4 mm²",25],
 [25,H,"3×6 mm²",25,H,"5×6 mm²",25],
 [32,H,"3×6 mm²",25,R,"5G6 mm²",40],
 [40,H,"3×10 mm²",32,R,"5G10 mm²",40],
 [50,H,"3×16 mm²",32,R,"5G10 mm²",40],
 [63,H,"3×16 mm²",32,R,"5G16 mm²",50],
 [80,H,"3×25 mm²",40,R,"5G25 mm²",63],
 [100,H,"3×35 mm²",50,R,"5G35 mm²",75],
 [125,R,"3×(1×50 mm²)",63,R,"5G50 mm²",75],
 [160,R,"3×(1×70 mm²)",63,R,"5G70 mm²",90],
 [200,R,"3×(1×95 mm²)",75,R,"5G95 mm²",110],
 [250,R,"3×(1×120 mm²)",90,R,"5G150 mm²",125]
].map(Object.freeze));
export function circuitReference(mode,amps,voltage){
 const row=REFERENCES.find(r=>r[0]===amps);
 if(!row || !["mono","tri"].includes(mode) || !Number.isFinite(voltage) || voltage<1 || voltage>1000) return null;
 const i=mode==="mono"?1:4;
 return {amps,voltage,protection:(mode==="mono"?2:4)+"×"+amps+" A",kva:(mode==="mono"?1:Math.sqrt(3))*voltage*amps/1000,cable:row[i],section:row[i+1],tube:row[i+2]};
}
const fmt=n=>n.toLocaleString("es-ES",{minimumFractionDigits:2,maximumFractionDigits:2});
export function referenceText(r){return r.protection+" | "+fmt(r.kva)+" kVA | "+r.cable+" "+r.section+" | Tubo Ø "+r.tube+" mm";}
export function initUnifilar({container,canOpen}){
 let mounted=false;
 function close(){container.classList.add("hidden");container.replaceChildren();mounted=false;}
 function open(){
  if(!canOpen()){close();return false;}
  container.classList.remove("hidden");
  if(mounted)return true;
  mounted=true;
  container.innerHTML=`<header class="lga-head"><div><span class="lga-kicker">OFICINA TÉCNICA · HERRAMIENTAS</span><h2>Circuitos y unifilares</h2><p>Potencia aparente, cableado y tubo · Cu · AS · bajo tubo</p></div><span class="lga-private">Herramienta de Sergio</span></header>
  <div class="lga-form"><fieldset><legend>01 · Consulta rápida</legend><div class="lga-fields">
  <label for="uniMode">Circuito<select id="uniMode"><option value="mono">Monofásico (2 polos)</option><option value="tri" selected>Trifásico (4 polos)</option></select></label>
  <label for="uniAmps">Calibre del automático<select id="uniAmps">${REFERENCES.map(r=>'<option value="'+r[0]+'"'+(r[0]===16?' selected':'')+'>'+r[0]+' A</option>').join("")}</select></label>
  <label for="uniMonoV">Tensión monofásica (V)<input id="uniMonoV" type="number" min="1" max="1000" step="any" value="230" inputmode="decimal"></label>
  <label for="uniTriV">Tensión trifásica (V)<input id="uniTriV" type="number" min="1" max="1000" step="any" value="400" inputmode="decimal"></label>
  </div><p class="lga-hint">S = U × In / 1000 (mono); S = √3 × U × In / 1000 (tri). No equivale a demanda prevista ni potencia activa.</p></fieldset></div>
  <div class="lga-result"><h3>02 · Referencia seleccionada</h3><div id="uniResult" class="lga-metrics" aria-live="polite"></div><p class="lga-note">Predimensionado orientativo. No es una comprobación de intensidad admisible ni de ocupación del tubo.</p><div class="lga-actions"><button type="button" class="secondary-button" id="uniCopy">Copiar al unifilar</button><button type="button" class="secondary-button" id="uniReset">Restablecer</button><span id="uniFeedback" role="status" class="lga-hint"></span></div><label for="uniText">Texto para AutoCAD</label><div class="lga-fields"><input id="uniText" readonly type="text"></div></div>
  <div class="lga-table-card"><h3>03 · Tabla completa (10–250 A)</h3><p class="lga-hint">Selecciona un calibre en la tabla para consultarlo arriba. Potencias recalculadas con las tensiones indicadas.</p><div class="lga-scroll"><table><thead><tr><th rowspan="2" scope="col">In (A)</th><th colspan="4" scope="colgroup">Monofásico</th><th colspan="4" scope="colgroup">Trifásico</th></tr><tr>${["kVA","Cable","Sección","Ø tubo (mm)","kVA","Cable","Sección","Ø tubo (mm)"].map(s=>'<th scope="col">'+s+'</th>').join("")}</tr></thead><tbody id="uniRows"></tbody></table></div></div>
  <details class="lga-notes"><summary>Hipótesis, alcance y fuente</summary><p>Tabla PROSOEL, revisión 13/11/2026. Cobre, cable AS, tubo superficial/empotrado en mampostería, 40 °C, un circuito sin agrupamiento; referencias B1/B2. Fase, neutro y PE iguales por simplicidad. 3×1,5 son tres unipolares; 5G16 incluye PE; 3×(1×50) son tres cables unipolares.</p><p>Verificar Iz corregida ≥ In, caída de tensión, cortocircuito, protección, armónicos/neutro, PE y ocupación real. Los diámetros no son mínimos universales del REBT. Para 160–250 A estudiar bandeja, embarrado o alternativas. No sumar kVA teóricos como demanda del proyecto.</p><p>Fuente: PROSOEL_Tabla_Unifilares_10A_250A(1).xlsx, hojas Tabla PROSOEL y Criterios y fuentes. <a href="https://www.boe.es/eli/es/rd/2002/08/02/842/con" target="_blank" rel="noopener noreferrer">REBT</a>.</p></details>`;
  const q=id=>container.querySelector("#"+id);
  const mode=q("uniMode"),amps=q("uniAmps"),mono=q("uniMonoV"),tri=q("uniTriV"),result=q("uniResult"),rows=q("uniRows"),copy=q("uniCopy"),output=q("uniText"),feedback=q("uniFeedback");
  function update(){
   if(!canOpen()){close();return;}
   feedback.textContent="";
   const v1=mono.valueAsNumber,v3=tri.valueAsNumber, n=Number(amps.value);
   const r=circuitReference(mode.value,n,mode.value==="mono"?v1:v3);
   copy.disabled=!r;output.value=r?referenceText(r):"";
   result.innerHTML=r?[["Potencia aparente",fmt(r.kva)+" kVA"],["Protección",r.protection],["Cable · sección",r.cable+" · "+r.section],["Tubo orientativo","Ø "+r.tube+" mm"]].map(([label,value])=>'<div><span>'+label+'</span><strong>'+value+'</strong></div>').join(""):'<p class="lga-alert">Introduce una tensión válida (1–1000 V).</p>';
   rows.innerHTML=REFERENCES.map(row=>{
    const m=circuitReference("mono",row[0],v1),t=circuitReference("tri",row[0],v3);
    return '<tr class="'+(row[0]===n?'lga-selected':'')+'"><th scope="row"><button type="button" class="secondary-button" data-amps="'+row[0]+'" aria-pressed="'+(row[0]===n)+'">'+row[0]+'</button></th>'+[m?fmt(m.kva):"—",row[1],row[2],row[3],t?fmt(t.kva):"—",row[4],row[5],row[6]].map(v=>'<td>'+v+'</td>').join("")+'</tr>';
   }).join("");
  }
  for(const field of [mode,amps,mono,tri])field.addEventListener("input",update);
  rows.addEventListener("click",e=>{const b=e.target.closest("button[data-amps]");if(b){amps.value=b.dataset.amps;update();}});
  q("uniReset").addEventListener("click",()=>{mode.value="tri";amps.value="16";mono.value="230";tri.value="400";update();});
  copy.addEventListener("click",async()=>{if(!canOpen()||!output.value)return;try{await navigator.clipboard.writeText(output.value);feedback.textContent="Copiado.";}catch{output.focus();output.select();feedback.textContent="Seleccionado: pulsa Ctrl+C para copiar.";}});
  update();return true;
 }
 return {open,close};
}
