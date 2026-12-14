// R03B.2: local XLSX/PDF -> preview -> SQL RPC payload. No network or database writes.
import {spawnSync} from 'node:child_process';
import {realpathSync, writeFileSync} from 'node:fs';
import {dirname, basename, resolve, relative, isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {parseArgs} from 'node:util';
import {prepareOfferBatch} from '../app/static/catalog_offer_import.mjs';

const here=dirname(fileURLToPath(import.meta.url));
const repo=realpathSync(resolve(here,'..'));
const length=(s)=>typeof s==='string'?[...s.trim()].length:0;
const iso=(s)=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s);
const decimal=(n)=>typeof n==='number'&&Number.isFinite(n)&&/^-?\d{1,14}(\.\d{1,10})?$/.test(JSON.stringify(n));
const scalar=(v)=>v===null||(typeof v==='string'&&[...v].length<=4000)||(typeof v==='number'&&Number.isFinite(v));
const limit=(v,min,max)=>length(v)>=min&&length(v)<=max;

export function buildImportPayload(input,asOf){
  const preview=prepareOfferBatch(input,asOf);
  const summary={...preview.summary,controls:input.control.length-1};
  const rejected=[...preview.rejected];
  const reject=(sheet,row,reason)=>rejected.push({sheet,row,reason});
  const history=input.history.slice(1),conditions=input.conditions.slice(1),control=input.control.slice(1);
  if(!limit(input.provider,1,100)||!limit(input.filename,1,350)||history.length+conditions.length<1||history.length+conditions.length>10000||!control.length||control.length>10000) reject('Lote',0,'Límites de almacenamiento');
  for(const [i,r] of history.entries()){
    if(!Array.isArray(r)||r.length!==24) continue;
    if(!r.every(scalar)||!limit(r[2],1,200)||!limit(r[3],1,200)||!limit(r[18],1,100)||!iso(r[15])||(r[16]!==null&&r[16]!==''&&!iso(r[16]))||!r.slice(6,15).every(decimal)) reject('Histórico',i+5,'Formato de almacenamiento');
  }
  for(const [i,r] of conditions.entries()){
    if(!Array.isArray(r)||r.length!==10) continue;
    if(!r.every(scalar)||!limit(r[0],1,200)||!limit(r[8],1,100)||!iso(r[6])||(r[7]!==null&&r[7]!==''&&!iso(r[7]))||(r[3]!==null&&!decimal(r[3]))||(r[1]!==null&&typeof r[1]!=='string')) reject('Condiciones',i+5,'Formato de almacenamiento');
  }
  for(const [i,r] of control.entries()){
    if(!Array.isArray(r)||r.length!==14||!r.every(scalar)||!limit(r[0],1,100)||!iso(r[1])||!length(r[12])) reject('Control PDF',i+5,'Formato de almacenamiento');
  }
  const payload={provider:input.provider.trim(),filename:input.filename.trim(),sha256:input.sha256,pdf_sha256:input.pdf_sha256,history,conditions,control};
  // Allow headroom for PostgreSQL jsonb rendering and the transport envelope.
  if(Buffer.byteLength(JSON.stringify(payload),'utf8')>1_500_000) reject('Lote',0,'Tamaño máximo del payload');
  return {summary:{...summary,rejected:rejected.length,estimate_ready:0},rejected,payload:rejected.length?null:payload};
}

export function readLocalBatch(xlsx,pdf,provider,python='python'){
  const child=spawnSync(python,[join(here,'catalog_offer_xlsx.py'),xlsx,pdf,'--provider',provider],{encoding:'utf8',maxBuffer:12_000_000,timeout:120_000,windowsHide:true});
  if(child.error||child.status!==0) throw Error('Lector XLSX/PDF rechazó los archivos; consultar el lector local para detalles');
  return JSON.parse(child.stdout);
}

export function savePrivatePayload(path,payload){
  if(!payload) throw Error('No se exporta un lote rechazado');
  const parent=realpathSync(dirname(resolve(path)));
  const dest=join(parent,basename(path));
  const rel=relative(repo,dest);
  if(rel===''||(!rel.startsWith('..'+(process.platform==='win32'?'\\':'/'))&&rel!=='..'&&!isAbsolute(rel))) throw Error('El destino debe estar fuera del repositorio');
  // Exclusive creation: no overwrite or following an existing symlink.
  writeFileSync(dest,JSON.stringify(payload)+'\n',{flag:'wx',mode:0o600});
}

function todayMadrid(){
  const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Europe/Madrid',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());
  const get=(type)=>parts.find(p=>p.type===type).value;
  return `${get('year')}-${get('month')}-${get('day')}`;
}

function main(){
  const {values,positionals}=parseArgs({options:{provider:{type:'string',default:'ON-ELEC'},'as-of':{type:'string',default:todayMadrid()},python:{type:'string',default:'python'},out:{type:'string'}},allowPositionals:true,strict:true});
  if(positionals.length!==2) throw Error('Uso: node scripts/catalog_offer_prepare.mjs XLSX PDF [--as-of AAAA-MM-DD] [--out JSON_PRIVADO]');
  const result=buildImportPayload(readLocalBatch(...positionals,values.provider,values.python),values['as-of']);
  console.log(JSON.stringify({summary:result.summary,rejected:result.rejected,exported:false}));
  if(!result.payload){process.exitCode=2;return;}
  if(values.out){savePrivatePayload(values.out,result.payload);console.log('Payload local creado; no se ha importado a la base de datos.');}
}
if(process.argv[1]&&pathToFileURL(resolve(process.argv[1])).href===import.meta.url){try{main();}catch(e){console.error('STOP: preparación local fallida');process.exitCode=2;}}
