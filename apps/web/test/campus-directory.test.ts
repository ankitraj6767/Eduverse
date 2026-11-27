import assert from 'node:assert/strict';
import test from 'node:test';
import {CAMPUS_DIRECTORY_MANAGE,CAMPUS_DIRECTORY_READ,campusCreateInput,campusGrants,campusId,campusLabelInput,campusReceipt,
  campusRow,campusSearch,canEditCampus,canRetireCampus,checkedCampusUpdate,parseCampusPage,sameCampusSnapshot}
  from '../lib/campus-directory-contracts.ts';
import {makeCampusReview,openCampusReview} from '../lib/campus-directory-review.ts';

const id=(index:number)=>'07df6910-0c06-44e1-a973-'+String(index).padStart(12,'0');
const entry={id:id(1),code:'STEM_NORTH',label:'North Learning Centre',state:'ACTIVE',revision:0} as const;
test('matches campus code and neutral label canonicalization and Java content/length bounds',()=>{
  assert.deepEqual(campusCreateInput.parse({code:' \tstem_north ',label:'  Cafe\u0301 – A1\u3000'}),{code:'STEM_NORTH',label:'Café – A1'});
  assert.equal(campusLabelInput.parse('𐐀'.repeat(100)), '𐐀'.repeat(100));
  for(const label of ['𐐀'.repeat(101),' '.repeat(256)+'A','  –  ','Ⅲ','<script>','Room\nFive','🧪','\u00a0Room Five','A\u202eB'])
    assert.equal(campusLabelInput.safeParse(label).success,false);
  for(const code of ['-A','a'.repeat(33),'a\nB','K','\u00a0A','x'.repeat(129)])
    assert.equal(campusCreateInput.safeParse({code,label:'A'}).success,false);
  assert.equal(campusCreateInput.safeParse({code:'A',label:'A',address:'no'}).success,false);
});
test('strict wire schemas and exact cursor reject duplicate, descending and unrelated input',()=>{
  assert.equal(campusId.safeParse(entry.id+'\n').success,false);
  assert.equal(campusId.safeParse(entry.id.toUpperCase()).success,false);
  for(const query of [{after:''},{after:[entry.id,entry.id]},{after:entry.id,limit:'100'},{tenant:'wrong'}])
    assert.equal(campusSearch.safeParse(query).success,false);
  assert.equal(campusRow.safeParse({...entry,schoolId:id(2)}).success,false);
  assert.equal(campusRow.safeParse({...entry,code:'STEM_NORTH\n'}).success,false);
  assert.equal(campusReceipt.safeParse({id:entry.id,revision:Number.MAX_SAFE_INTEGER+1}).success,false);
  assert.equal(campusReceipt.safeParse({id:entry.id,revision:0,label:'No row data in receipt'}).success,false);
  const rows=Array.from({length:31},(_,i)=>({...entry,id:id(i+1)}));
  assert.deepEqual(parseCampusPage(rows),{rows:rows.slice(0,30),next:id(30)});
  assert.throws(()=>parseCampusPage(rows,id(1)));
  assert.throws(()=>parseCampusPage([rows[1],rows[0]]));
  assert.throws(()=>parseCampusPage([rows[0],rows[0]]));
  assert.throws(()=>parseCampusPage([...rows,{...entry,id:id(32)}]));
  assert.deepEqual(parseCampusPage([rows[30]],id(30)),{rows:[rows[30]],next:undefined});
});
test('independent rights and server-verified no-op/terminal revisions',()=>{
  assert.deepEqual(campusGrants([CAMPUS_DIRECTORY_MANAGE],{canRead:true,canManage:true}),{canRead:false,canManage:true});
  assert.deepEqual(campusGrants([CAMPUS_DIRECTORY_READ],{canRead:true,canManage:true}),{canRead:true,canManage:false});
  assert.deepEqual(campusGrants([CAMPUS_DIRECTORY_READ,CAMPUS_DIRECTORY_MANAGE],{canRead:true,canManage:false}),{canRead:true,canManage:false});
  assert.deepEqual(campusGrants(['schools.modules.manage'],{canRead:true,canManage:true}),{canRead:false,canManage:false});
  assert.equal(canEditCampus({...entry,state:'RETIRED'}),false);
  assert.equal(canRetireCampus({...entry,revision:Number.MAX_SAFE_INTEGER}),false);
  assert.equal(sameCampusSnapshot(entry,{...entry,revision:1}),false);
  assert.equal(sameCampusSnapshot(entry,{...entry,label:'Unreviewed'}),false);
  assert.equal(checkedCampusUpdate({id:entry.id,revision:0},entry,entry.label),true);
  assert.equal(checkedCampusUpdate({id:entry.id,revision:1},entry,'Other label'),false);
  assert.equal(checkedCampusUpdate({id:entry.id,revision:1},entry),false);
  assert.throws(()=>checkedCampusUpdate({id:id(2),revision:1},entry));
  assert.throws(()=>checkedCampusUpdate({id:entry.id,revision:0},entry));
  assert.throws(()=>checkedCampusUpdate({id:entry.id,revision:1},entry,entry.label));
});
test('private review snapshot rejects changed browser session, tampering and an expired ticket',async(t)=>{
  const key=new Uint8Array(32),scope={school:id(99),schoolLabel:'Fictional Orchard School',prior:entry};
  const ticket=await makeCampusReview(key,'fixture-session-A',scope);
  assert.equal(ticket.includes(entry.label),false);
  assert.deepEqual(await openCampusReview(key,'fixture-session-A',ticket),scope);
  assert.equal(await openCampusReview(key,'fixture-session-B',ticket),null);
  assert.equal(await openCampusReview(key,'',ticket),null);
  assert.equal(await openCampusReview(key,'fixture-session-A',ticket+'.bad'),null);
  assert.equal(await openCampusReview(key,'fixture-session-A','x'.repeat(3501)),null);
  t.mock.timers.enable({apis:['Date'],now:Date.now()+9*60_000});
  assert.equal(await openCampusReview(key,'fixture-session-A',ticket),null);
});
