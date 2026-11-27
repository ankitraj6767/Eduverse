import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const child='ac691000-0000-4000-8000-000000000001', other='ac691000-0000-4000-8000-000000000002';
const yearId='ac692000-0000-4000-8000-000000000001', classId='ac693000-0000-4000-8000-000000000001';
const ids=['ac694000-0000-4000-8000-000000000001','ac694000-0000-4000-8000-000000000002','ac694000-0000-4000-8000-000000000003'];
const discovery='/calendar-event-registration/capabilities', original='/calendar-events', toggle='/modules/event_registration';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed calendar last-seat race, exact own history, and guardian scope leave original calendar unchanged', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_EVENT_REGISTRATION_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed event registration fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actors=['registrar','reviewer','publisher','guardian','student'];
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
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
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    const expectation=Array.isArray(status)?status:[status];
    assert.ok(expectation.includes(result.status),actor+' '+method+' '+path+' expected '+expectation+' got '+result.status);
    if(result.status===204||result.status>=400)return expectation.length===1?null:{status:result.status};
    if(path.includes('calendar'))assert.equal(result.headers.get('cache-control'),'no-store');
    const json=await result.json();
    return expectation.length===1?json:{status:result.status,json};
  }
  const enabled=(value,expectedRevision)=>({enabled:value,expectedRevision});
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('registrar',school,'/modules',200)).find(row=>row.key==='event_registration'),
      {key:'event_registration',enabled:false,revision:0});
    await req('publisher',school,discovery,404);
    await req('publisher',school,toggle,403,'PUT',enabled(true,0));
    await req('registrar',school,toggle,200,'PUT',enabled(true,0));
  }
  await req(null,cedar,discovery,401);
  const {schoolToday}=await req('reviewer',cedar,discovery,200);
  const date=(today,days)=>new Date(Date.parse(today+'T00:00:00Z')+days*86_400_000).toISOString().slice(0,10);
  const flags=(canReadCapacity,canManageCapacity,canRegisterSelf,canReadLinkedChildren)=>({
    canReadCapacity,canManageCapacity,canRegisterSelf,canReadLinkedChildren,schoolToday,
  });
  assert.deepEqual(await req('reviewer',cedar,discovery,200),flags(true,false,false,false));
  assert.deepEqual(await req('publisher',cedar,discovery,200),flags(false,true,false,false));
  assert.deepEqual(await req('student',cedar,discovery,200),flags(false,false,true,false));
  assert.deepEqual(await req('registrar',cedar,discovery,200),flags(false,false,true,false));
  assert.deepEqual(await req('guardian',cedar,discovery,200),flags(false,false,false,true));

  const startsOn=date(schoolToday,6);
  const create=(title,kind='EVENT')=>({title,kind,yearId,classId,startsOn,endsOn:startsOn});
  const publication=(event)=>original+'/'+event.id+'/state';
  const publish=(event)=>({expectedRevision:event.revision,state:'PUBLISHED'});
  const title='Synthetic Original Published Event';
  const candidate=await req('registrar',cedar,original,201,'POST',create(title));
  const noDraft=original+'/'+candidate.id+'/registration-capacity';
  await req('publisher',cedar,noDraft+'/context',404);
  const event=await req('registrar',cedar,publication(candidate),200,'PUT',publish(candidate));
  assert.equal(event.state,'PUBLISHED');
  assert.ok(uuid.test(event.id));
  const closureDraft=await req('registrar',cedar,original,201,'POST',create('Synthetic Closure','CLOSURE'));
  const closure=await req('registrar',cedar,publication(closureDraft),200,'PUT',publish(closureDraft));
  await req('publisher',cedar,original+'/'+closure.id+'/registration-capacity/context',404);
  const calendarList=original+'?from='+startsOn+'&to='+startsOn;
  const fingerprint=await req('registrar',cedar,calendarList,200);
  const unchanged=async()=>assert.deepEqual(await req('registrar',cedar,calendarList,200),fingerprint);

  const cap=original+'/'+event.id+'/registration-capacity', own='/my-calendar/events/'+event.id+'/registration';
  const linked=own+'/children/'+child, otherChild=own+'/children/'+other;
  const cancels=(id)=>own+'/'+id+'/cancellation';
  const expectedRevision=(value)=>({expectedRevision:value});
  const request=(operationId)=>({operationId});
  const config={enabled:true,capacity:1,opensOn:date(schoolToday,-1),closesOn:date(schoolToday,3),expectedRevision:0};
  await req('publisher',willow,cap+'/context',404);
  await req('reviewer',willow,cap,404);
  await req('publisher',cedar,original+'?from='+startsOn+'&to='+startsOn,403);
  assert.deepEqual(await req('publisher',cedar,cap+'/context',200),{eventId:event.id,title,startsOn});
  await req('publisher',cedar,cap,403);
  await req('student',cedar,cap+'/context',403);
  await req('reviewer',cedar,cap,403,'PUT',config);
  const noCapacity={enabled:false,capacity:null,reserved:0,opensOn:null,closesOn:null,revision:0,schoolToday};
  assert.deepEqual(await req('reviewer',cedar,cap,200),noCapacity);
  await req('publisher',cedar,cap,400,'PUT',{...config,closesOn:startsOn});
  assert.deepEqual(await req('publisher',cedar,cap,200,'PUT',config),{eventId:event.id,revision:1});
  await req('publisher',cedar,cap,409,'PUT',config);
  const capacity=(reserved,revision=1,enabled=true)=>({
    enabled,capacity:1,reserved,opensOn:config.opensOn,closesOn:config.closesOn,revision,schoolToday,
  });
  assert.deepEqual(await req('reviewer',cedar,cap,200),capacity(0));

  const member=(registration,{enabled=true,accepting=true,seatAvailable=false,canRegister=false,canCancel=false}={})=>({
    enabled,accepting,seatAvailable,canRegister,canCancel,opensOn:config.opensOn,closesOn:config.closesOn,schoolToday,registration,
  });
  const racers=['student','registrar'];
  for(const actor of racers){
    assert.deepEqual(await req(actor,cedar,own,200),member(null,{seatAvailable:true,canRegister:true}));
  }
  await req('student',cedar,own,400,'POST',{...request(ids[0]),studentId:other});
  await req('guardian',cedar,own,404,'POST',request(ids[0]));
  await req('guardian',cedar,otherChild,404);
  assert.deepEqual(await req('guardian',cedar,linked,200),member(null,{seatAvailable:true}));
  await unchanged();

  let release;
  const start=new Promise(resolve=>{release=resolve;});
  const contenders=racers.map((actor,i)=>start.then(()=>req(actor,cedar,own,[201,409],'POST',request(ids[i]))));
  release();
  const results=await Promise.all(contenders);
  assert.deepEqual(results.map(r=>r.status).sort((a,b)=>a-b),[201,409]);
  const index=results.findIndex(r=>r.status===201), winner=racers[index], loser=racers[1-index];
  const seat=results[index].json, won=request(ids[index]);
  assert.ok(uuid.test(seat.id));
  assert.deepEqual(seat,{id:seat.id,state:'REGISTERED',revision:0});
  assert.deepEqual(await req(winner,cedar,own,200),member(seat,{canCancel:true}));
  assert.deepEqual(await req(loser,cedar,own,200),member(null));
  assert.deepEqual(await req('guardian',cedar,linked,200),member(winner==='student'?seat:null));
  assert.deepEqual(await req('reviewer',cedar,cap,200),capacity(1));
  assert.deepEqual(await req(winner,cedar,own,200,'POST',won),seat);
  await req(loser,cedar,own,409,'POST',won);
  await req(loser,cedar,cancels(seat.id),404,'PUT',expectedRevision(0));
  await req('guardian',cedar,cancels(seat.id),404,'PUT',expectedRevision(0));
  await req(winner,cedar,cancels(seat.id),409,'PUT',expectedRevision(1));

  assert.deepEqual(await req('publisher',cedar,cap,200,'PUT',{...config,enabled:false,expectedRevision:1}),{eventId:event.id,revision:2});
  assert.deepEqual(await req('reviewer',cedar,cap,200),capacity(1,2,false));
  const cancelled={id:seat.id,state:'CANCELLED',revision:1};
  assert.deepEqual(await req(winner,cedar,cancels(seat.id),200,'PUT',expectedRevision(0)),cancelled);
  assert.deepEqual(await req(winner,cedar,own,200),member(cancelled,{enabled:false,accepting:false}));
  assert.deepEqual(await req(winner,cedar,own,200,'POST',won),seat);
  await req(winner,cedar,cancels(seat.id),409,'PUT',expectedRevision(0));
  assert.deepEqual(await req('reviewer',cedar,cap,200),capacity(0,2,false));
  await unchanged();

  assert.deepEqual(await req('publisher',cedar,cap,200,'PUT',{...config,expectedRevision:2}),{eventId:event.id,revision:3});
  const current=await req('student',cedar,own,201,'POST',request(ids[2]));
  assert.ok(uuid.test(current.id)&&current.id!==seat.id);
  assert.deepEqual(current,{id:current.id,state:'REGISTERED',revision:0});
  const familyView=await req('guardian',cedar,linked,200);
  assert.deepEqual(familyView,member(current));
  assert.deepEqual(await req('student',cedar,own,200),member(current,{canCancel:true}));
  await req('guardian',cedar,otherChild,404);
  for(const value of [...subjects,...ids,child,other,seat.id]){
    assert.equal(JSON.stringify(familyView).includes(value),false);
  }
  await req('registrar',cedar,'/students/'+child+'/guardians',204,'DELETE',{subject:subjects[3]});
  await req('guardian',cedar,linked,404);
  assert.deepEqual(await req('guardian',cedar,discovery,200),flags(false,false,false,false));
  assert.deepEqual(await req('student',cedar,own,200),member(current,{canCancel:true}));
  assert.deepEqual(await req('reviewer',cedar,cap,200),capacity(1,3));
  await unchanged();
});
