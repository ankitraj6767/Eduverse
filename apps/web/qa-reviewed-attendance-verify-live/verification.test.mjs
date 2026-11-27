import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const year='ad781000-0000-4000-8000-000000000001', foreignYear='ad781000-0000-4000-8000-000000000002';
const cls='ad782000-0000-4000-8000-000000000001', otherCls='ad782000-0000-4000-8000-000000000002';
const foreignCls='ad782000-0000-4000-8000-000000000003';
const unmarked='ad783000-0000-4000-8000-000000000001', first='ad783000-0000-4000-8000-000000000002';
const second='ad783000-0000-4000-8000-000000000003', other='ad783000-0000-4000-8000-000000000004';
const foreign='ad783000-0000-4000-8000-000000000005';
const operationId='ad784000-0000-4000-8000-000000000001', unknown='ad784000-0000-4000-8000-000000000002';
const toggle='/modules/attendance_reviewed_batches';
const classPath=(year,cls)=>'/academic-years/'+year+'/classes/'+cls;
const route=(year,cls,day)=>classPath(year,cls)+'/attendance/'+day;
function dateRelative(days){
  const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{
    timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit',
  }).formatToParts(new Date()).map(v=>[v.type,v.value]));
  return new Date(Date.UTC(Number(parts.year),Number(parts.month)-1,Number(parts.day)+days)).toISOString().slice(0,10);
}

test('signed exact verification is read-only, historical and closes on current scope or policy denial', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_REVIEWED_ATTENDANCE_VERIFY_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed receipt verification fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actors={manager:'registrar',teacher:'reviewer',otherMarker:'publisher',viewOnly:'guardian',otherClass:'student'};
  const token=(actor)=>{
    const raw=tokens?.[actors[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  };
  const subject=(actor)=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub;
  const subjects=Object.keys(actors).map(subject);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(id=>/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/.test(id)));
  async function req(actor,path,status,method='GET',body,school=cedar){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400||status===204)return null;
    if(path.includes('/batch/reviewed')){
      assert.ok(reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase()).includes('no-store'));
    }
    return reply.json();
  }
  const day=dateRelative(-2), another=dateRelative(-3), tomorrow=dateRelative(1);
  const local=route(year,cls,day), write=local+'/batch/reviewed', verify=write+'/verify', cap=write+'/capabilities';
  const prev=route(year,cls,another)+'/batch/reviewed/verify', foreignPath=route(foreignYear,foreignCls,day)+'/batch/reviewed/verify';
  const mark=(studentId,status,expectedRevision=0)=>({studentId,status,expectedRevision});
  const marks=[mark(first,'PRESENT'),mark(second,'LATE')], review={operationId,marks};
  const check=(actor,payload,status=200,path=verify,school=cedar)=>req(actor,path,status,'POST',payload,school);
  const nullReceipt={receipt:null};
  await req(null,cap,401);
  await check(null,review,401);
  await req('teacher',cap,404);
  await check('teacher',review,404);
  for(const school of [cedar,willow]){
    await req('manager',toggle,200,'PUT',{enabled:true,expectedRevision:0},school);
  }
  assert.deepEqual(await req('teacher',cap,200),{enabled:true});
  await req('viewOnly',cap,403);
  await req('otherClass',cap,403);
  await req('teacher',route(year,cls,tomorrow)+'/batch/reviewed/capabilities',400);
  await req('teacher',cap,403,'GET',undefined,willow);
  await req('manager',cap,404,'GET',undefined,willow);
  await check('viewOnly',review,403);
  await check('otherClass',review,403);
  await check('teacher',review,403,verify,willow);
  await check('manager',review,404,foreignPath,willow);
  await check('teacher',{operationId,marks:[marks[0],mark(other,'PRESENT')]},404);
  await check('teacher',{operationId,marks:[marks[0],mark(foreign,'PRESENT')]},404);
  await check('teacher',{operationId,marks:[marks[0],marks[0]]},400);
  assert.deepEqual(await check('teacher',review),nullReceipt);
  const reverse={operationId,marks:[...marks].reverse()};
  assert.deepEqual(await check('teacher',reverse),nullReceipt);
  assert.deepEqual(await req('viewOnly',local,200),[]);

  const receipt={operationId,appliedCount:2};
  assert.deepEqual(await req('teacher',write,201,'PUT',review),receipt); // the only reviewed write
  const confirmed={receipt};
  assert.deepEqual(await check('teacher',review),confirmed);
  assert.deepEqual(await check('teacher',reverse),confirmed);
  assert.deepEqual(await check('teacher',{operationId,marks:[marks[0],mark(second,'ABSENT')]}),nullReceipt);
  assert.deepEqual(await check('teacher',{operationId,marks:[marks[0],mark(second,'LATE',1)]}),nullReceipt);
  assert.deepEqual(await check('teacher',{operationId,marks:[marks[0]]}),nullReceipt);
  assert.deepEqual(await check('teacher',{operationId:unknown,marks}),nullReceipt);
  assert.deepEqual(await check('teacher',review,200,prev),nullReceipt);
  assert.deepEqual(await check('otherMarker',review),nullReceipt);
  assert.deepEqual(await check('teacher',review),confirmed);
  for(const privateValue of [...subjects,first,second,unmarked,'studentId','marks','expectedRevision','reviewDigest']){
    assert.equal(JSON.stringify(confirmed).includes(privateValue),false);
  }

  // An explicit later V77 legacy edit changes the real current mark. The
  // verification result remains only the original durable receipt.
  assert.deepEqual(await req('teacher',local+'/batch',200,'PUT',{marks:[mark(first,'EXCUSED',1)]}),
    {marks:[{studentId:first,status:'EXCUSED',revision:2}]});
  const current=[{studentId:first,status:'EXCUSED',revision:2},{studentId:second,status:'LATE',revision:1}];
  assert.deepEqual(await check('teacher',review),confirmed);
  assert.deepEqual(await req('viewOnly',local,200),current);
  await req('manager','/modules/attendance-corrections-required',200,'PUT',{enabled:true,expectedRevision:0});
  await check('teacher',{operationId,marks:[mark(first,'EXCUSED',1)]},422);
  assert.deepEqual(await check('teacher',review),confirmed);

  const event=await req('manager','/calendar-events',201,'POST',{
    yearId:year,classId:cls,kind:'CLOSURE',title:'Synthetic Verification Closure',startsOn:day,endsOn:day,
  });
  await req('manager','/calendar-events/'+event.id+'/state',200,'PUT',{state:'PUBLISHED',expectedRevision:0});
  assert.deepEqual(await req('teacher',cap,200),{enabled:true}); // discovery is not permission to act
  await check('teacher',review,423);
  await req('manager',classPath(year,cls)+'/staff',204,'DELETE',{subject:subject('teacher')});
  await req('teacher',cap,403);
  await check('teacher',review,403);
  assert.deepEqual(await req('viewOnly',local,200),current);
  assert.deepEqual(await req('manager',route(foreignYear,foreignCls,day),200,'GET',undefined,willow),[]);
});
