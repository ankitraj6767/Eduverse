import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001';
const willow='ab100000-0000-4000-8000-000000000002';
const capabilities='/facilities/capabilities',catalogue='/facilities/categories',setting='/modules/facilities';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const roomOf=(category,room)=>catalogue+'/'+category+'/items/'+room;

test('signed facility scopes keep exact local offsets, retry receipts and private cancellation', {timeout:75_000}, async()=>{
  const file=process.env.EDUVERSE_SMOKE_FACILITIES_FIXTURE;
  if(!file)throw new Error('Prepare the disposable facilities fixture first.');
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
  const moduleState=(enabled,revision)=>({key:'facilities',enabled,revision});
  for(const school of [cedar,willow]){
    const modules=await req('registrar',school,'/modules',200);
    assert.deepEqual(modules.find(value=>value.key==='facilities'),moduleState(false,0));
    for(const actor of actors.slice(0,4))await req(actor,school,capabilities,403);
    await req('guardian',school,setting,403,'PUT',{enabled:true,expectedRevision:0});
    assert.deepEqual(await req('registrar',school,setting,200,'PUT',{enabled:true,expectedRevision:0}),moduleState(true,1));
  }
  await req(null,cedar,capabilities,401);
  const grantFlags={
    registrar:[false,true,false,false,false],reviewer:[true,false,false,false,false],
    publisher:[false,false,true,false,true],guardian:[false,false,false,true,false],student:[false,false,false,true,false],
  };
  const flags=['canReadCatalogue','canManageCatalogue','canReadReservations','canBook','canManageReservations'];
  for(const actor of actors){
    const cap=await req(actor,cedar,capabilities,200);
    assert.deepEqual(flags.map(key=>cap[key]),grantFlags[actor]);
  }
  await req('reviewer',cedar,setting,403,'PUT',{enabled:false,expectedRevision:1});
  const {schoolToday,timezone}=await req('guardian',cedar,capabilities,200);
  assert.equal(timezone,'Asia/Kolkata');
  assert.match(schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  // School-local tomorrow is safely in the future, including while crossing UTC midnight.
  const tomorrow=day=>new Date(Date.parse(day+'T00:00:00Z')+86_400_000).toISOString().slice(0,10);
  const day=tomorrow(schoolToday);
  const willowDay=tomorrow((await req('publisher',willow,capabilities,200)).schoolToday);
  const time=(hours)=>day+'T'+hours+':00+05:30';

  const category={code:'QA-LABS',label:'Synthetic Lab Category'};
  await req('reviewer',cedar,catalogue,403,'POST',category);
  await req('guardian',cedar,catalogue,403);
  const cedarCategory=await req('registrar',cedar,catalogue,201,'POST',category);
  const willowCategory=await req('registrar',willow,catalogue,201,'POST',{...category,label:'Synthetic Other School Category'});
  const secondCategory=await req('registrar',cedar,catalogue,201,'POST',{code:'QA-OTHER',label:'Synthetic Other Category'});
  const payload={code:'QA-ROOM',label:'Synthetic Lab',capacity:16};
  const rooms=(id)=>catalogue+'/'+id+'/items';
  const local=await req('registrar',cedar,rooms(cedarCategory.id),201,'POST',payload);
  const foreign=await req('registrar',willow,rooms(willowCategory.id),201,'POST',{...payload,label:'Synthetic Other School Lab'});
  const localOther=await req('registrar',cedar,rooms(secondCategory.id),201,'POST',{...payload,code:'QA-OTHER-ROOM'});
  assert.ok(uuid.test(local.id)&&uuid.test(foreign.id)&&local.id!==foreign.id);
  const exact=roomOf(cedarCategory.id,local.id),opposite=roomOf(willowCategory.id,foreign.id);
  assert.equal((await req('reviewer',cedar,exact,200)).label,payload.label);
  assert.equal((await req('reviewer',willow,opposite,200)).label,'Synthetic Other School Lab');
  await req('reviewer',willow,exact,404);
  await req('reviewer',cedar,opposite,404);
  await req('reviewer',cedar,roomOf(secondCategory.id,local.id),404);
  const bookings=exact+'/reservations',foreignBookings=opposite+'/reservations';
  const schedule=(path,localDay)=>path+'?from='+localDay+'&to='+localDay;
  const window=schedule(bookings,day);
  const original={startsAt:time('10:00'),endsAt:time('10:30'),operationId:crypto.randomUUID()};
  const exactOwn=(id)=>bookings+'/'+id+'/cancellation';
  const revision=(expectedRevision)=>({expectedRevision});
  await req('guardian',cedar,window,403);
  await req('reviewer',cedar,window,403);
  for(const actor of ['registrar','reviewer','publisher'])await req(actor,cedar,bookings,403,'POST',original);
  await req('publisher',willow,window,404);
  assert.deepEqual(await req('publisher',willow,schedule(foreignBookings,willowDay),200),[]);
  await req('guardian',willow,bookings,404,'POST',original);
  await req('guardian',cedar,foreignBookings,404,'POST',original);
  await req('guardian',cedar,bookings,400,'POST',{...original,startsAt:day+'T10:00:00Z',endsAt:day+'T10:30:00Z'});
  await req('guardian',cedar,bookings,400,'POST',{...original,staffSubject:subjects[0]});

  const receipt=await req('guardian',cedar,bookings,201,'POST',original);
  assert.ok(uuid.test(receipt.id));
  assert.deepEqual(receipt,{id:receipt.id,revision:0});
  assert.deepEqual(await req('guardian',cedar,bookings,200,'POST',original),receipt);
  await req('student',cedar,bookings,409,'POST',original);
  await req('guardian',cedar,bookings,409,'POST',{...original,endsAt:time('10:31')});
  const utc=(value)=>new Date(value).toISOString().replace('.000Z','Z');
  await req('guardian',cedar,bookings,409,'POST',{...original,startsAt:utc(original.startsAt),endsAt:utc(original.endsAt)});
  await req('student',cedar,bookings,409,'POST',{startsAt:time('10:15'),endsAt:time('10:45'),operationId:crypto.randomUUID()});
  const adjacent={startsAt:time('10:30'),endsAt:time('11:00'),operationId:crypto.randomUUID()};
  const peer=await req('student',cedar,bookings,201,'POST',adjacent);
  const view=(record,input,state='BOOKED',rev=0)=>({id:record.id,startsAt:input.startsAt,endsAt:input.endsAt,timezone,state,revision:rev});
  const expected1=view(receipt,original),expected2=view(peer,adjacent);
  const read=async()=> (await req('publisher',cedar,window,200)).sort((a,b)=>a.startsAt.localeCompare(b.startsAt));
  const before=await read();
  assert.deepEqual(before,[expected1,expected2]);
  for(const denied of [...subjects,original.operationId,adjacent.operationId])assert.ok(!JSON.stringify(before).includes(denied));

  await req('student',cedar,exactOwn(receipt.id),404,'PUT',revision(0));
  await req('registrar',cedar,exactOwn(receipt.id),403,'PUT',revision(0));
  await req('publisher',willow,foreignBookings+'/'+receipt.id+'/cancellation',404,'PUT',revision(0));
  await req('publisher',cedar,roomOf(secondCategory.id,localOther.id)+'/reservations/'+receipt.id+'/cancellation',404,'PUT',revision(0));
  await req('guardian',cedar,exactOwn(receipt.id),409,'PUT',revision(1));
  assert.deepEqual(await read(),before);
  assert.deepEqual(await req('guardian',cedar,exactOwn(receipt.id),200,'PUT',revision(0)),{id:receipt.id,revision:1});
  await req('guardian',cedar,exactOwn(receipt.id),409,'PUT',revision(0));
  assert.deepEqual(await read(),[view(receipt,original,'CANCELLED',1),expected2]);
  assert.deepEqual(await req('publisher',cedar,exactOwn(peer.id),200,'PUT',revision(0)),{id:peer.id,revision:1});
  assert.deepEqual(await req('guardian',cedar,bookings,200,'POST',original),receipt);
  assert.deepEqual(await read(),[view(receipt,original,'CANCELLED',1),view(peer,adjacent,'CANCELLED',1)]);
  assert.deepEqual(await req('publisher',willow,schedule(foreignBookings,willowDay),200),[]);
});
