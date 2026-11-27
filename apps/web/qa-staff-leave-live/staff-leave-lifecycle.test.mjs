import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001';
const willow='ab100000-0000-4000-8000-000000000002';
const off='ab100000-0000-4000-8000-000000000003';
const cap='/staff-leave/capabilities',config='/staff-leave/categories',own='/my-staff-leave/requests',queue='/staff-leave/review';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const ownerFields=['categoryId','categoryLabel','endsOn','id','revision','startsOn','state'];
const reviewFields=[...ownerFields,'staffLabel'].sort();

test('signed staff leave stays school-scoped and privately approves an exact request once', {timeout:75_000}, async()=>{
  const file=process.env.EDUVERSE_SMOKE_STAFF_LEAVE_FIXTURE;
  if(!file)throw new Error('Prepare the signed disposable staff-leave fixture first.');
  const {tokens}=JSON.parse(await readFile(file,'ascii'));
  function bearer(actor){
    const value=tokens?.[actor];
    if(typeof value!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(value))throw new Error('Missing synthetic bearer for '+actor);
    return value;
  }
  const subjects=['registrar','reviewer','publisher','guardian','student'].map(actor=>
    JSON.parse(Buffer.from(bearer(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function req(actor,school,path,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+bearer(actor));
    if(body)headers.set('Content-Type','application/json');
    const result=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(6_000),
    });
    assert.equal(result.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400)return null;
    assert.equal(result.headers.get('cache-control'),'no-store');
    return result.json();
  }
  const decision=(expectedRevision)=>({decision:'APPROVE',expectedRevision});
  const terminal=(id)=>own+'/'+id;
  const reviewer=(id)=>queue+'/'+id;
  const decide=(id)=>reviewer(id)+'/decision';
  const timestamp=(day,add)=>{
    assert.match(day,/^\d{4}-\d{2}-\d{2}$/);
    return new Date(Date.parse(day+'T00:00:00Z')+add*86_400_000).toISOString().slice(0,10);
  };
  const administration=await req('registrar',cedar,cap,200);
  assert.equal(administration.canRequest,true);
  assert.equal(administration.canReview,true);
  assert.equal(administration.canConfigure,true);
  await req('registrar',off,cap,403);
  await req('registrar',off,config,403,'POST',{code:'QA-GENERAL',label:'Synthetic General Leave'});
  await req('registrar',off,own,403);
  await req('registrar',off,queue,403);
  await req(null,cedar,cap,401);
  await req('student',cedar,cap,403);
  await req('reviewer',cedar,own,403);
  await req('reviewer',cedar,config,403);
  await req('guardian',cedar,queue,403);
  await req('registrar',willow,cap,403);
  await req('publisher',cedar,cap,403);

  const cedarCategory=await req('registrar',cedar,config,201,'POST',{code:'QA-GENERAL',label:'Synthetic General Leave'});
  assert.ok(uuid.test(cedarCategory.id));
  const willowCategory=await req('publisher',willow,config,201,'POST',{code:'QA-GENERAL',label:'Synthetic Other-School Leave'});
  const willowAdmin=await req('publisher',willow,cap,200);
  const from=(categoryId,day)=>({categoryId,startsOn:timestamp(day,1),endsOn:timestamp(day,2),
    operationId:crypto.randomUUID()});
  const payload=from(cedarCategory.id,administration.schoolToday);
  const other=await req('publisher',willow,own,201,'POST',from(willowCategory.id,willowAdmin.schoolToday));
  await req('registrar',cedar,own,404,'POST',{...payload,categoryId:willowCategory.id});
  await req('reviewer',cedar,own,403,'POST',payload);
  const mine=await req('registrar',cedar,own,201,'POST',payload);
  assert.ok(uuid.test(mine.id));
  assert.deepEqual(Object.keys(mine).sort(),ownerFields);
  assert.ok(!JSON.stringify(mine).includes(payload.operationId));
  assert.deepEqual(mine,{
    id:mine.id,categoryId:cedarCategory.id,categoryLabel:'Synthetic General Leave',
    startsOn:payload.startsOn,endsOn:payload.endsOn,state:'PENDING',revision:0,
  });
  assert.deepEqual(await req('registrar',cedar,own,200,'POST',payload),mine);
  await req('registrar',cedar,own,409,'POST',{...payload,endsOn:timestamp(administration.schoolToday,3)});
  await req('registrar',cedar,own,409,'POST',{...payload,operationId:crypto.randomUUID()});
  assert.deepEqual(await req('registrar',cedar,own,200),[mine]);
  await req('guardian',cedar,terminal(mine.id),404);
  await req('guardian',cedar,terminal(mine.id)+'/withdrawal',404,'PUT',{expectedRevision:0});
  await req('publisher',willow,terminal(mine.id),404);
  await req('reviewer',willow,reviewer(mine.id),404);
  await req('reviewer',willow,decide(mine.id),404,'PUT',decision(0));
  await req('reviewer',cedar,reviewer(other.id),404);
  await req('reviewer',cedar,decide(other.id),404,'PUT',decision(0));
  assert.equal((await req('reviewer',willow,reviewer(other.id),200)).state,'PENDING');

  // The real signed owner also carries reviewer/admin authority, so this is a self-approval guard, not missing permission.
  assert.deepEqual(await req('registrar',cedar,queue,200),[]);
  await req('registrar',cedar,reviewer(mine.id),404);
  await req('registrar',cedar,decide(mine.id),403,'PUT',decision(0));
  const pending=await req('reviewer',cedar,reviewer(mine.id),200);
  assert.deepEqual(Object.keys(pending).sort(),reviewFields);
  for(const subject of subjects)assert.ok(!JSON.stringify(pending).includes(subject));
  assert.ok(typeof pending.staffLabel==='string'&&pending.staffLabel.trim().length>0);
  await req('reviewer',cedar,decide(mine.id),409,'PUT',decision(1));
  const approved=await req('reviewer',cedar,decide(mine.id),200,'PUT',decision(0));
  assert.equal(approved.state,'APPROVED');
  assert.equal(approved.revision,1);
  assert.deepEqual(Object.keys(approved).sort(),reviewFields);
  await req('reviewer',cedar,decide(mine.id),409,'PUT',decision(1));
  await req('registrar',cedar,terminal(mine.id)+'/withdrawal',409,'PUT',{expectedRevision:1});
  const terminalOwner={...mine,state:'APPROVED',revision:1};
  assert.deepEqual(await req('registrar',cedar,terminal(mine.id),200),terminalOwner);
  assert.deepEqual(await req('registrar',cedar,own,200,'POST',payload),terminalOwner);
  assert.deepEqual(await req('registrar',cedar,own,200),[terminalOwner]);
  assert.deepEqual(await req('reviewer',cedar,queue,200),[]);
  assert.equal((await req('publisher',willow,terminal(other.id),200)).revision,0);
});
