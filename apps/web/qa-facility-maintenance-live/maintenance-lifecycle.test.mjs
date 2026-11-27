import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001';
const willow='ab100000-0000-4000-8000-000000000002';
const maintenance='/facilities/maintenance/capabilities',catalogue='/facilities/categories',setting='/modules/facilities';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const roomOf=(category,room)=>catalogue+'/'+category+'/items/'+room;

test('signed maintenance grants preserve exact private ownership and existing room booking', {timeout:75_000}, async()=>{
  const file=process.env.EDUVERSE_SMOKE_FACILITY_MAINTENANCE_FIXTURE;
  if(!file)throw new Error('Prepare the disposable maintenance fixture first.');
  const {tokens}=JSON.parse(await readFile(file,'ascii'));
  const actors=['registrar','reviewer','publisher','guardian','student'];
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic token for '+actor);
    return raw;
  }
  const subjects=actors.map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function req(actor,school,path,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const result=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(6_000),
    });
    assert.equal(result.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400)return null;
    if(path.startsWith('/facilities/'))assert.equal(result.headers.get('cache-control'),'no-store');
    return result.json();
  }
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('registrar',school,'/modules',200)).find(row=>row.key==='facilities'),
      {key:'facilities',enabled:false,revision:0});
    for(const actor of actors.slice(1,4))await req(actor,school,maintenance,403);
    await req('guardian',school,setting,403,'PUT',{enabled:true,expectedRevision:0});
    await req('registrar',school,setting,200,'PUT',{enabled:true,expectedRevision:0});
  }
  await req(null,cedar,maintenance,401);
  await req('registrar',cedar,maintenance,403);
  await req('student',willow,maintenance,403);
  for(const [actor,flags] of Object.entries({
    reviewer:{canReport:false,canRead:true,canManage:false},
    publisher:{canReport:false,canRead:false,canManage:true},
    guardian:{canReport:true,canRead:false,canManage:false},
    student:{canReport:true,canRead:false,canManage:false},
  }))assert.deepEqual(await req(actor,cedar,maintenance,200),flags);

  async function makeRoom(school,code){
    const category=await req('registrar',school,catalogue,201,'POST',{code,label:'Synthetic '+code});
    const room=await req('registrar',school,catalogue+'/'+category.id+'/items',201,'POST',{
      code,label:'Synthetic Room '+code,capacity:10,
    });
    assert.ok(uuid.test(category.id)&&uuid.test(room.id));
    return roomOf(category.id,room.id);
  }
  const local=await makeRoom(cedar,'QA-MAINT-LOCAL');
  const peerRoom=await makeRoom(cedar,'QA-MAINT-PEER');
  const foreign=await makeRoom(willow,'QA-MAINT-FOREIGN');
  const own=(room)=>room+'/maintenance/my-requests';
  const queue=(room)=>room+'/maintenance/requests';
  const {schoolToday,timezone}=await req('guardian',cedar,'/facilities/capabilities',200);
  assert.equal(timezone,'Asia/Kolkata');
  const date=new Date(Date.parse(schoolToday+'T00:00:00Z')+86_400_000).toISOString().slice(0,10);
  const bookingInput={startsAt:date+'T10:00:00+05:30',endsAt:date+'T10:30:00+05:30',operationId:crypto.randomUUID()};
  const booking=await req('guardian',cedar,local+'/reservations',201,'POST',bookingInput);
  const schedule=local+'/reservations?from='+date+'&to='+date;
  const expectedSchedule=[{id:booking.id,startsAt:bookingInput.startsAt,endsAt:bookingInput.endsAt,timezone,state:'BOOKED',revision:0}];
  const bookingUnchanged=async()=>assert.deepEqual(await req('publisher',cedar,schedule,200),expectedSchedule);
  await bookingUnchanged();

  const issue={kind:'LIGHTING',summary:'Ceiling fixture flickers',operationId:crypto.randomUUID()};
  const otherIssue={kind:'FURNISHINGS',summary:'Cabinet hinge is loose',operationId:crypto.randomUUID()};
  const receipt=(id,state,revision)=>({id,state,revision});
  await req('reviewer',cedar,own(local),403,'POST',issue);
  await req('publisher',cedar,own(local),403,'POST',issue);
  await req('guardian',willow,own(local),404,'POST',issue);
  await req('guardian',cedar,own(foreign),404,'POST',issue);
  await req('guardian',cedar,own(local),400,'POST',{...issue,reporterSubject:subjects[4]});
  await req('guardian',cedar,own(local),400,'POST',{...issue,summary:'Fixture\u2028flickers'});
  const first=await req('guardian',cedar,own(local),201,'POST',issue);
  const second=await req('student',cedar,own(local),201,'POST',otherIssue);
  assert.ok(uuid.test(first.id)&&uuid.test(second.id)&&first.id!==second.id);
  assert.deepEqual(first,receipt(first.id,'OPEN',0));
  assert.deepEqual(second,receipt(second.id,'OPEN',0));
  const reporterExact=own(local)+'/'+first.id;
  const otherExact=own(local)+'/'+second.id;
  const readerExact=queue(local)+'/'+first.id;
  const statePath=readerExact+'/state';
  const change=(state,expectedRevision)=>({state,expectedRevision});
  const revision=(expectedRevision)=>({expectedRevision});
  const checkDTO=(item,expected,source)=>{
    const {reportedAt,changedAt,...fields}=item;
    assert.ok(Number.isFinite(Date.parse(reportedAt))&&Date.parse(changedAt)>=Date.parse(reportedAt));
    assert.deepEqual(fields,{...expected,kind:source.kind,summary:source.summary});
  };
  const firstOpen=await req('guardian',cedar,reporterExact,200);
  const secondOpen=await req('student',cedar,otherExact,200);
  checkDTO(firstOpen,first,issue);
  checkDTO(secondOpen,second,otherIssue);
  assert.deepEqual(await req('guardian',cedar,own(local),200),[firstOpen]);
  assert.deepEqual(await req('student',cedar,own(local),200),[secondOpen]);
  await req('guardian',cedar,otherExact,404);
  await req('student',cedar,reporterExact,404);
  await req('student',cedar,reporterExact+'/cancellation',404,'PUT',revision(0));
  await req('guardian',cedar,queue(local),403);
  await req('reviewer',cedar,own(local),403);
  await req('publisher',cedar,queue(local),403);
  await req('publisher',cedar,readerExact,403);
  await req('reviewer',cedar,statePath,403,'PUT',change('TRIAGED',0));
  await req('guardian',cedar,statePath,403,'PUT',change('TRIAGED',0));
  await req('reviewer',willow,queue(foreign)+'/'+first.id,404);
  await req('publisher',willow,queue(foreign)+'/'+first.id+'/state',404,'PUT',change('TRIAGED',0));
  await req('publisher',cedar,queue(peerRoom)+'/'+first.id+'/state',404,'PUT',change('TRIAGED',0));
  assert.deepEqual(await req('reviewer',cedar,queue(peerRoom),200),[]);
  assert.deepEqual(await req('reviewer',willow,queue(foreign),200),[]);
  assert.deepEqual(await req('reviewer',cedar,readerExact,200),firstOpen);
  assert.deepEqual(new Set((await req('reviewer',cedar,queue(local),200)).map(row=>row.id)),new Set([first.id,second.id]));
  await req('student',cedar,own(local),409,'POST',issue);
  await req('guardian',cedar,own(local),409,'POST',{...issue,summary:'Ceiling fixture failed'});
  await req('publisher',cedar,statePath,409,'PUT',change('RESOLVED',0));
  await bookingUnchanged();

  for(const [next,expectedRevision] of [['TRIAGED',0],['IN_PROGRESS',1],['RESOLVED',2]]){
    assert.deepEqual(await req('publisher',cedar,statePath,200,'PUT',change(next,expectedRevision)),
      receipt(first.id,next,expectedRevision+1));
    await req('publisher',cedar,statePath,409,'PUT',change(next,expectedRevision));
    await req('guardian',cedar,reporterExact+'/cancellation',409,'PUT',revision(expectedRevision+1));
    await bookingUnchanged();
  }
  await req('publisher',cedar,statePath,409,'PUT',change('TRIAGED',3));
  assert.deepEqual(await req('guardian',cedar,own(local),200,'POST',{...issue,summary:'  '+issue.summary+'  '}),first);
  const after=await req('guardian',cedar,reporterExact,200);
  checkDTO(after,receipt(first.id,'RESOLVED',3),issue);
  assert.equal(after.reportedAt,firstOpen.reportedAt);
  assert.deepEqual(await req('reviewer',cedar,readerExact,200),after);
  assert.deepEqual(await req('student',cedar,otherExact+'/cancellation',200,'PUT',revision(0)),
    receipt(second.id,'CANCELLED',1));
  const finalRows=await req('reviewer',cedar,queue(local),200);
  assert.equal(finalRows.length,2);
  assert.deepEqual(finalRows.find(row=>row.id===first.id),after);
  checkDTO(finalRows.find(row=>row.id===second.id),receipt(second.id,'CANCELLED',1),otherIssue);
  const exposed=JSON.stringify(finalRows);
  for(const privateValue of [...subjects,issue.operationId,otherIssue.operationId,bookingInput.operationId]){
    assert.equal(exposed.includes(privateValue),false);
  }
  await bookingUnchanged();
});
