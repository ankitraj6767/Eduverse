import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const year='ad771000-0000-4000-8000-000000000001', foreignYear='ad771000-0000-4000-8000-000000000002';
const cls='ad772000-0000-4000-8000-000000000001', otherCls='ad772000-0000-4000-8000-000000000002';
const foreignCls='ad772000-0000-4000-8000-000000000003';
const newStudent='ad773000-0000-4000-8000-000000000001', first='ad773000-0000-4000-8000-000000000002';
const second='ad773000-0000-4000-8000-000000000003', other='ad773000-0000-4000-8000-000000000004';
const foreign='ad773000-0000-4000-8000-000000000005';
const operationId='ad774000-0000-4000-8000-000000000001', badOperation='ad774000-0000-4000-8000-000000000002';
const toggle='/modules/attendance_reviewed_batches';
const classPath=(year,cls)=>'/academic-years/'+year+'/classes/'+cls;
const attendance=(year,cls,day)=>classPath(year,cls)+'/attendance/'+day;

function dateRelative(days){
  const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{
    timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit',
  }).formatToParts(new Date()).map(v=>[v.type,v.value]));
  const date=Date.UTC(Number(parts.year),Number(parts.month)-1,Number(parts.day)+days);
  return new Date(date).toISOString().slice(0,10);
}

test('signed reviewed attendance has one atomic durable receipt and does not unset prior authorization boundaries', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_REVIEWED_ATTENDANCE_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed reviewed attendance fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const aliases={manager:'registrar',teacher:'reviewer',secondTeacher:'publisher',viewOnly:'guardian',otherTeacher:'student'};
  function token(actor){
    const value=tokens?.[aliases[actor]];
    if(typeof value!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(value))throw new Error('Missing synthetic bearer for '+actor);
    return value;
  }
  const subjectOf=(actor)=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub;
  assert.equal(new Set(Object.keys(aliases).map(subjectOf)).size,5);
  async function response(actor,route,allowed,method='GET',body,school=cedar){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+school+route,
      {method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000)});
    const list=Array.isArray(allowed)?allowed:[allowed];
    assert.ok(list.includes(reply.status),(actor??'anonymous')+' '+method+' '+route+' expected '+list+' got '+reply.status);
    if(reply.status===204||reply.status>=400)return {status:reply.status};
    if(route.endsWith('/batch/reviewed')){
      assert.ok(reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase()).includes('no-store'));
    }
    return {status:reply.status,body:await reply.json()};
  }
  const req=async(...args)=>(await response(...args)).body;
  const day=dateRelative(-2), legacyDay=dateRelative(-3), future=dateRelative(1);
  const local=attendance(year,cls,day), legacy=attendance(year,cls,legacyDay);
  const reviewed=(base)=>base+'/batch/reviewed';
  const mark=(studentId,status,expectedRevision=0)=>({studentId,status,expectedRevision});
  const marks=[mark(first,'PRESENT'),mark(second,'LATE')];
  const body={operationId,marks};
  const put=(actor,route,status,body,school)=>req(actor,route,status,'PUT',body,school);
  assert.deepEqual((await req('manager','/modules',200)).find(v=>v.key==='attendance_reviewed_batches'),
    {key:'attendance_reviewed_batches',enabled:false,revision:0});
  await put(null,reviewed(local),401,body);
  await put('teacher',reviewed(local),404,body);
  await put('teacher',toggle,403,{enabled:true,expectedRevision:0});
  const old=await put('teacher',legacy+'/batch',200,{marks:[mark(newStudent,'EXCUSED')]});
  assert.deepEqual(old,{marks:[{studentId:newStudent,status:'EXCUSED',revision:1}]});
  assert.deepEqual(await req('teacher',local,200),[]);
  for(const school of [cedar,willow]){
    await put('manager',toggle,200,{enabled:true,expectedRevision:0},school);
  }

  await put('viewOnly',reviewed(local),403,body);
  await put('otherTeacher',reviewed(local),403,body);
  await put('teacher',reviewed(local),403,body,willow);
  await put('manager',reviewed(local),404,body,willow);
  const foreignBase=attendance(foreignYear,foreignCls,day);
  await put('manager',reviewed(foreignBase),404,body,willow);
  await put('teacher',reviewed(local),404,{operationId:badOperation,marks:[marks[0],mark(foreign,'PRESENT')]});
  await put('teacher',reviewed(local),404,{operationId:badOperation,marks:[marks[0],mark(other,'PRESENT')]});
  await put('teacher',reviewed(local),400,{operationId:badOperation,marks:[marks[0],marks[0]]});
  await put('teacher',reviewed(attendance(year,cls,future)),400,body);
  assert.deepEqual(await req('viewOnly',local,200),[]);

  let start;
  const gate=new Promise(resolve=>{start=resolve;});
  const pending=[body,{operationId,marks:[...marks].reverse()}].map(payload=>
    gate.then(()=>response('teacher',reviewed(local),[200,201],'PUT',payload)));
  start();
  const commits=await Promise.all(pending);
  const receipt={operationId,appliedCount:2};
  assert.deepEqual(commits.map(value=>value.status).sort((a,b)=>a-b),[200,201]);
  for(const outcome of commits)assert.deepEqual(outcome.body,receipt);
  assert.deepEqual(await put('teacher',reviewed(local),200,body),receipt);
  assert.deepEqual(await put('teacher',reviewed(local),200,{operationId,marks:[...marks].reverse()}),receipt);
  await put('teacher',reviewed(local),409,{operationId,marks:[marks[0],mark(second,'ABSENT')]});
  await put('teacher',reviewed(legacy),409,body);
  await put('secondTeacher',reviewed(local),409,body);
  // In sorted order the new selected learner would be written before the
  // stale second mark. Both the temporary earlier write and audit must roll back.
  await put('teacher',reviewed(local),409,{operationId:badOperation,marks:[mark(second,'ABSENT'),mark(newStudent,'PRESENT')]});
  const expected=[{studentId:first,status:'PRESENT',revision:1},{studentId:second,status:'LATE',revision:1}];
  const assertRows=async()=>assert.deepEqual(await req('viewOnly',local,200),expected);
  await assertRows();

  // A reviewed batch cannot bypass the school policy that changes to an
  // existing mark must go through the formal correction workflow.
  const correctionsToggle='/modules/attendance-corrections-required';
  await put('manager',correctionsToggle,200,{enabled:true,expectedRevision:0});
  await put('teacher',reviewed(local),422,{operationId:badOperation,marks:[mark(first,'ABSENT',1)]});
  await assertRows();

  // Module pause does not implicitly delete or expose the durable receipt.
  await put('manager',toggle,200,{enabled:false,expectedRevision:1});
  await put('teacher',reviewed(local),404,body);
  await assertRows();
  await put('manager',toggle,200,{enabled:true,expectedRevision:2});
  assert.deepEqual(await put('teacher',reviewed(local),200,body),receipt);

  const closure=await req('manager','/calendar-events',201,'POST',{
    yearId:year,classId:cls,title:'Synthetic School Closure',kind:'CLOSURE',startsOn:day,endsOn:day,
  });
  const close='/calendar-events/'+closure.id+'/state';
  await put('manager',close,200,{state:'PUBLISHED',expectedRevision:0});
  await put('teacher',reviewed(local),423,body);
  await put('teacher',reviewed(local),423,{operationId:badOperation,marks:[mark(newStudent,'PRESENT')]});
  await put('teacher',local+'/batch',423,{marks:[mark(newStudent,'PRESENT')]});
  await assertRows();
  await put('manager',close,200,{state:'CANCELLED',expectedRevision:1});
  assert.deepEqual(await put('teacher',reviewed(local),200,body),receipt);
  await req('manager',classPath(year,cls)+'/staff',204,'DELETE',{subject:subjectOf('teacher')});
  await put('teacher',reviewed(local),403,body);
  await assertRows();
  assert.deepEqual(await req('manager',foreignBase,200,'GET',undefined,willow),[]);
});
