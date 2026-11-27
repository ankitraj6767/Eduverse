import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const year='ad731000-0000-4000-8000-000000000001', term='ad732000-0000-4000-8000-000000000001';
const subject='ad733000-0000-4000-8000-000000000001';
const primary='ad734000-0000-4000-8000-000000000001', other='ad734000-0000-4000-8000-000000000002';
const freshClass='ad734000-0000-4000-8000-000000000003', unrelated='ad734000-0000-4000-8000-000000000004';
const slot='ad735000-0000-4000-8000-000000000001', conflict='ad735000-0000-4000-8000-000000000002', adjacent='ad735000-0000-4000-8000-000000000003';
const mine='/my-timetable-substitutions', profile=mine+'/profile';
const cap='/timetable-substitutions/capabilities', modulePath='/modules/timetable_substitutions';
const classPath=(cls)=>'/academic-years/'+year+'/classes/'+cls;
const timetable=(cls)=>classPath(cls)+'/terms/'+term+'/timetable';
const occurrence=(cls,id,day)=>timetable(cls)+'/'+id+'/substitutions/'+day;
const window=(day)=>mine+'?from='+day+'&to='+day;
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed teacher cover is one opted-in Tuesday, does not mint grants or change the original timetable', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_TEACHER_COVER_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed teacher cover fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actor={draft:'registrar',publish:'reviewer',cover:'publisher',outside:'guardian',old:'student'};
  function jwt(who){
    const token=tokens?.[actor[who]];
    if(typeof token!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token))throw new Error('Missing synthetic bearer for '+who);
    return token;
  }
  const subjectOf=(who)=>JSON.parse(Buffer.from(jwt(who).split('.')[1],'base64url')).sub;
  const subjects=Object.keys(actor).map(subjectOf);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(v=>uuid.test(v)));
  async function req(who,path,status,method='GET',body,school=cedar){
    const headers=new Headers();
    if(who)headers.set('Authorization','Bearer '+jwt(who));
    if(body)headers.set('Content-Type','application/json');
    const response=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(response.status,status,(who??'anonymous')+' '+method+' '+path);
    if(status>=400)return null;
    if(path.includes('substitutions')&&!path.startsWith('/modules')){
      assert.ok(response.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase()).includes('no-store'));
    }
    return response.json();
  }
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('draft','/modules',200,'GET',undefined,school)).find(row=>row.key==='timetable_substitutions'),
      {key:'timetable_substitutions',enabled:false,revision:0});
    await req('draft',cap,403,'GET',undefined,school);
    await req('draft',modulePath,200,'PUT',{enabled:true,expectedRevision:0},school);
  }
  await req(null,cap,401);
  await req('publish',modulePath,403,'PUT',{enabled:false,expectedRevision:1});
  await req('draft',profile,403);
  const {schoolToday,timezone}=await req('draft',cap,200);
  assert.equal(timezone,'Asia/Kolkata');
  const capabilities=(canRead,canDraft,canPublish,canCover)=>({canRead,canDraft,canPublish,canCover,schoolToday,timezone});
  assert.deepEqual(await req('draft',cap,200),capabilities(true,true,true,false));
  assert.deepEqual(await req('publish',cap,200),capabilities(true,false,true,false));
  assert.deepEqual(await req('cover',cap,200),capabilities(false,false,false,true));
  const today=Date.parse(schoolToday+'T00:00:00Z'), tuesday=(2-new Date(today).getUTCDay()+7)%7||7;
  const day=(add)=>new Date(today+add*86_400_000).toISOString().slice(0,10);
  const selected=day(tuesday), following=day(tuesday+7), wrongDay=day(tuesday+1);
  const primaryDay=occurrence(primary,slot,selected), conflictingDay=occurrence(other,conflict,selected);
  const adjacentDay=occurrence(primary,adjacent,selected);
  const baseline=await req('old',timetable(primary),200);
  assert.ok(baseline.some(row=>row.id===slot&&row.startsAt==='10:00'&&row.endsAt==='11:00'));
  await req('cover',timetable(unrelated),403);
  await req('cover','/exam-mark-sessions',403);
  assert.deepEqual(await req('cover',profile,200),{id:null,label:null,enabled:false});
  assert.deepEqual(await req('draft',primaryDay+'/candidates',200),[]);

  const opt=async(who,enabled)=>req(who,profile,200,'PUT',{enabled});
  const chosen=await opt('cover',true), unrelatedOpt=await opt('outside',true), originalOpt=await opt('old',true);
  assert.match(chosen.id,uuid);
  assert.deepEqual(chosen,{id:chosen.id,label:chosen.label,enabled:true});
  assert.ok(chosen.label.length>0);
  assert.deepEqual(await req('draft',primaryDay+'/candidates',200),[{id:chosen.id,label:chosen.label}]);
  assert.deepEqual(await req('draft',primaryDay+'/context',200),{
    coverOn:selected,startsAt:'10:00',endsAt:'11:00',timezone,classLabel:'Synthetic Primary Class',
    subjectLabel:'Synthetic cover subject',canDraftHere:true,
  });
  await req('publish',primaryDay+'/candidates',403);
  await req('cover',primaryDay+'/context',403);
  await req('draft',primaryDay+'/context',404,'GET',undefined,willow);
  await req('draft',occurrence(primary,slot,wrongDay)+'/context',404);
  await req('draft',occurrence(other,slot,selected)+'/context',404);
  await req('draft',primaryDay,404,'POST',{candidateId:unrelatedOpt.id});
  await req('draft',primaryDay,404,'POST',{candidateId:originalOpt.id});
  await req('draft',primaryDay,400,'POST',{candidateId:chosen.id,leaveReason:'Not accepted'});
  const proposed={candidateId:chosen.id};
  const write=(state,expectedRevision)=>({state,expectedRevision});
  const stored=(receipt,state,revision)=>({id:receipt.id,state,revision});
  const create=async(path)=>req('draft',path,201,'POST',proposed);
  const first=await create(primaryDay), blocked=await create(conflictingDay), neighbor=await create(adjacentDay);
  for(const row of [first,blocked,neighbor]){
    assert.match(row.id,uuid);
    assert.deepEqual(row,stored(row,'DRAFT',0));
  }
  const record=(path,row)=>path+'/'+row.id;
  const status=(path,row)=>record(path,row)+'/state';
  function authority(who,path,row,expect){
    return req(who,record(path,row)+'/actions',200).then(value=>assert.deepEqual(value,expect));
  }
  await req('draft',primaryDay,409,'POST',proposed);
  await authority('draft',primaryDay,first,{canAssign:false,canCancel:true});
  await authority('publish',primaryDay,first,{canAssign:true,canCancel:false});
  await req('draft',status(primaryDay,first),409,'PUT',write('ASSIGNED',0));
  await req('cover',status(primaryDay,first),403,'PUT',write('ASSIGNED',0));
  await req('publish',status(primaryDay,first),409,'PUT',write('ASSIGNED',1));
  assert.deepEqual(await req('cover',window(selected),200),[]);
  assert.deepEqual(await req('publish',status(primaryDay,first),200,'PUT',write('ASSIGNED',0)),stored(first,'ASSIGNED',1));
  await authority('publish',conflictingDay,blocked,{canAssign:false,canCancel:false});
  await req('publish',status(conflictingDay,blocked),409,'PUT',write('ASSIGNED',0));
  assert.deepEqual(await req('publish',status(adjacentDay,neighbor),200,'PUT',write('ASSIGNED',0)),stored(neighbor,'ASSIGNED',1));
  const expected=(item,period,startsAt,endsAt)=>({
    id:item.id,yearId:year,classId:primary,termId:term,periodId:period,coverOn:selected,startsAt,endsAt,timezone,
    subjectLabel:'Synthetic cover subject',classLabel:'Synthetic Primary Class',
  });
  const shifts=await req('cover',window(selected),200);
  assert.deepEqual(new Map(shifts.map(v=>[v.id,v])),new Map([
    [first.id,expected(first,slot,'10:00','11:00')],[neighbor.id,expected(neighbor,adjacent,'11:00','12:00')],
  ]));
  const projection=await req('publish',record(primaryDay,first),200);
  assert.deepEqual(projection,{...stored(first,'ASSIGNED',1),candidateId:chosen.id,candidateLabel:chosen.label,coverOn:selected,timezone});
  for(const value of [...subjects,'teacherSubject','leaveReason','authorSubject','publisherSubject']){
    assert.equal(JSON.stringify([projection,shifts]).includes(value),false);
  }
  assert.deepEqual(await req('outside',window(selected),200),[]);
  assert.deepEqual(await req('old',window(selected),200),[]);
  assert.deepEqual(await req('cover',window(following),200),[]);
  assert.deepEqual(await req('draft',occurrence(primary,slot,following),200),[]);
  assert.deepEqual(await req('old',timetable(primary),200),baseline);

  // Existing class assignment permits timetable read; cover adds no unrelated
  // class visibility, attendance write, class write, or examination grant.
  const pastAttendance=classPath(primary)+'/attendance/'+schoolToday;
  await req('cover',pastAttendance,200);
  await req('cover',pastAttendance+'/batch',403,'PUT',{
    marks:[{studentId:'ad739000-0000-4000-8000-000000000001',status:'PRESENT',expectedRevision:0}],
  });
  await req('cover',timetable(unrelated),403);
  await req('cover','/exam-mark-sessions',403);
  const legacy={weekday:2,startsAt:'10:20',endsAt:'10:50',subjectId:subject,teacherSubject:subjectOf('cover')};
  await req('cover',timetable(freshClass),403,'POST',legacy);
  await opt('cover',false);
  assert.deepEqual(await req('cover',window(selected),200),[]);
  assert.deepEqual(await req('publish',record(primaryDay,first),200),projection);
  await req('draft',modulePath,200,'PUT',{enabled:false,expectedRevision:1});
  await req('cover',window(selected),403);
  await req('draft',timetable(freshClass),409,'POST',legacy);
  await req('draft',modulePath,200,'PUT',{enabled:true,expectedRevision:2});
  await opt('cover',true);
  assert.deepEqual(new Map((await req('cover',window(selected),200)).map(v=>[v.id,v])),new Map(shifts.map(v=>[v.id,v])));
  assert.deepEqual(await req('draft',status(conflictingDay,blocked),200,'PUT',write('CANCELLED',0)),stored(blocked,'CANCELLED',1));
  await req('cover',status(primaryDay,first),403,'PUT',write('CANCELLED',1));
  assert.deepEqual(await req('publish',status(primaryDay,first),200,'PUT',write('CANCELLED',1)),stored(first,'CANCELLED',2));
  await req('publish',status(primaryDay,first),409,'PUT',write('ASSIGNED',2));
  assert.deepEqual(await req('cover',window(selected),200),[expected(neighbor,adjacent,'11:00','12:00')]);
  assert.deepEqual(await req('cover',window(following),200),[]);
  assert.deepEqual(await req('old',timetable(primary),200),baseline);
});
