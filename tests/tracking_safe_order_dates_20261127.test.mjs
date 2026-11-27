import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const paths=['drive-hourly-sync','drive-sync-preview'];
const row={id:1,source_row:8,order_reference:'26/001',order_date:'2026-11-17',supplier:'ALMACEN',responsible:'COMPRAS',delivery_location:'OBRA'};
const line={order_id:1,source_row:8,reference:'ABC',description:'Caja 100 x 100',requested_qty:2,observations:'',albaran:'',drive_line_finalized:false};
for(const name of paths){
 const parser=readFileSync(new URL('../supabase/functions/'+name+'/parser.ts',import.meta.url),'utf8');
 const compare=vm.runInNewContext(parser.slice(parser.indexOf('export function compareSource(')).replace(/^export /,'')+'\ncompareSource');
 const next={...row,order_date:'2026-11-25',lines:[line]};
 const diff=(order=next,oldLine=line,options={})=>compare([order],[row],[oldLine],options);
 test(name+' safe date',()=>{const d=diff();assert.equal(d.requires_review,false);assert.equal(d.counts.changed_order_dates,1);assert.equal(d.date_details[0].cell,'B8');});
 test(name+' reference conflict',()=>{const d=diff({...next,lines:[{...line,reference:'BAD'}]});assert.equal(d.requires_review,true);assert.ok(d.review_details.some(x=>x.cell==='G8'&&x.previous==='ABC'&&x.current==='BAD'));});
 test(name+' quantity plus date',()=>{assert.equal(diff({...next,lines:[{...line,requested_qty:3}]}).requires_review,true);});
 test(name+' date plus append blocked, ordinary append allowed',()=>{const lines=[line,{...line,source_row:9,reference:'OTHER'}];assert.equal(diff({...next,lines}).requires_review,true);assert.equal(diff({...row,lines}).requires_review,false);});
 test(name+' historical cutoff',()=>{assert.equal(diff(next,line,{priority_from:'2026-12-01'}).requires_review,true);});
 test(name+' reopening blocked and new receipt safe',()=>{assert.equal(diff(next,{...line,drive_line_finalized:true}).requires_review,true);assert.equal(diff({...next,lines:[{...line,drive_line_finalized:true}]}).requires_review,false);});
 test(name+' supplier change and whitespace',()=>{assert.equal(diff({...next,supplier:'OTHER'}).requires_review,true);assert.equal(diff({...next,lines:[{...line,description:'Caja 100\n x 100'}]}).requires_review,false);});
}
const sql=readFileSync(new URL('../supabase/migrations/20261127_093_tracking_safe_order_dates.sql',import.meta.url),'utf8');
test('atomic SQL requires matching quantity and rows, audits date and retains decisions',()=>{
 assert.match(sql,/v_date_changed and old_line\.requested_qty is distinct from v_qty/);
 assert.match(sql,/count\(distinct \(x\.value->>'source_row'\)::int\)/);
 assert.match(sql,/'order_date_change'/);
 assert.match(sql,/seen_order_lines<>order_line_count/);
 assert.match(sql,/received_line_reopened_requires_review/);
 assert.doesNotMatch(sql,/update public\.tracking_decisions/i);
});
