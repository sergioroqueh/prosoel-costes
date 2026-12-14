// R06F: local JSON validation and summary. No network or storage.
import {prepareOfferBatch} from "./catalog_offer_import.mjs";
const H = ["Familia","Subfamilia","Marca","Referencia","Descripción ofertada","Unidad precio","Cantidad oferta","Precio oferta €/unidad","Dto.","RAEE €/unidad","Neto €/unidad","Neto + RAEE €/unidad","Importe impreso sin RAEE","Importe calculado","Diferencia importe","Fecha oferta","Validez hasta","Estado a 14/12/26","Oferta nº","Página(s) PDF","Condición comercial","Seleccionada","Observaciones","Archivo fuente"];
const C = ["Marca","Código","Familia","Descuento","Tipo / texto","Condición","Fecha oferta","Validez hasta","Oferta nº","Página PDF"];
const V = ["Oferta nº","Fecha","Referencia oferta","Páginas PDF","Páginas internas","Líneas visibles","Registros histórico","Validez hasta","Bruto extraído","RAEE extraído","Bruto PDF","RAEE PDF","Control","Notas"];
const keys=["provider","filename","sha256","pdf_sha256","history","conditions","control"];
const object=x=>x!==null&&typeof x==="object"&&!Array.isArray(x);
const decimal=n=>typeof n==="number"&&Number.isFinite(n)&&/^-?\d{1,14}(\.\d{1,10})?$/.test(JSON.stringify(n));
const iso=s=>typeof s==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(s);
const scalar=v=>v===null||typeof v==="string"&&[...v].length<=4000||typeof v==="number"&&Number.isFinite(v);
export function inspectOnelecPayload(raw,asOf){
 if(typeof raw!=="string"||new TextEncoder().encode(raw).length>1500000)throw Error("JSON demasiado grande o inválido.");
 let p;try{p=JSON.parse(raw);}catch{throw Error("JSON inválido.");}
 if(!object(p)||Object.keys(p).length!==keys.length||keys.some(k=>!Object.hasOwn(p,k))||typeof p.provider!=="string"||p.provider.trim().toUpperCase()!=="ON-ELEC"||typeof p.filename!=="string"||!p.filename.trim()||p.filename.length>350||!["sha256","pdf_sha256"].every(k=>typeof p[k]==="string"&&/^[a-f0-9]{64}$/.test(p[k])))throw Error("Lote Onelec no válido.");
 for(const [name,n] of [["history",24],["conditions",10],["control",14]])if(!Array.isArray(p[name])||p[name].length>10000||p[name].some(r=>!Array.isArray(r)||r.length!==n||!r.every(scalar)))throw Error("Filas inválidas: "+name);
 if(!p.control.length||p.history.length+p.conditions.length<1||p.history.length+p.conditions.length>10000)throw Error("Tamaño de lote inválido.");
 if(p.history.some(r=>!r.slice(6,15).every(decimal)||!iso(r[15])||r[16]!==null&&r[16]!==""&&!iso(r[16]))||p.conditions.some(r=>r[3]!==null&&!decimal(r[3])||!iso(r[6])||r[7]!==null&&r[7]!==""&&!iso(r[7]))||p.control.some(r=>!iso(r[1])))throw Error("Formato comercial incompatible.");
 const preview=prepareOfferBatch({...p,history:[H,...p.history],conditions:[C,...p.conditions],control:[V,...p.control]},asOf);
 if(preview.rejected.length)throw Error("Lote rechazado: "+preview.rejected.length+" filas. Corrige el Excel original.");
 return {payload:p,summary:{...preview.summary,controls:p.control.length},estimateReady:false};
}
