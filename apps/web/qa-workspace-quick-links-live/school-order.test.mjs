import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const id=(part,number)=>'ad880000-0000-4000-800'+part+'-'+String(number).padStart(12,'0');
const root='/workspace-quick-links',config=root+'/configuration';
const calendarRole='/roles/'+id(0,4)+'/members';
const dates='?from=2025-03-01&to=2025-03-31';
const sourceCalendar='/calendar-events'+dates,sourceExams='/exam-sessions';
const [A,C,E,S]=['ACADEMIC_SETUP','CURRICULUM','EXAM_CALENDAR','SCHOOL_CALENDAR'];
const codes=[A,C,E,S];
const first=[S,C,E,A],second=[A,E,C,S];
const body=(expectedRevision,links)=>({expectedRevision,links});
const stored=(revision,links)=>({revision,links});
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed school pins preserve exact private order without revealing source data or granting access', {timeout: 75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_WORKSPACE_QUICK_LINKS_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed workspace quick links fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const slots={operator:'registrar',configure:'reviewer',reader:'publisher',academicManager:'guardian',learner:'student'};
  function token(actor){
    const raw=tokens?.[slots[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const subject=actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub;
  const subjects=Object.keys(slots).map(subject);
  assert.equal(new Set(subjects).size,5,'different real signer subjects');
  assert.ok(subjects.every(value=>uuid.test(value)));
  const privateMarkers=[...subjects,cedar,willow,id(1,1),id(2,1),id(5,1),id(5,2),
    'QA Private Calendar Sentinel','QA Private Exam Sentinel','QA Private Academic Class','QA Private Learner',
    '/workspace/','/academic-years','/calendar-events','/exam-sessions','https://','http://'];

  async function req(actor,path,expected,{school=cedar,method='GET',payload,wire}={}){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(payload!==undefined||wire!==undefined)headers.set('Content-Type','application/json');
    const response=await fetch(base+school+path,{method,headers,body:wire??(payload!==undefined?JSON.stringify(payload):undefined),
      redirect:'error',signal:AbortSignal.timeout(8_000)});
    const summary=(actor??'anonymous')+' '+method+' '+path;
    assert.ok((Array.isArray(expected)?expected:[expected]).includes(response.status),summary+': unexpected status '+response.status);
    const text=await response.text();
    if(response.status===204||response.status>=400)return {status:response.status,row:null};
    const row=JSON.parse(text);
    if(path===root||path===config){
      assert.ok(response.headers.get('cache-control')?.split(',').some(value=>value.trim().toLowerCase()==='no-store'),summary+': cache');
      assert.ok(!privateMarkers.some(value=>text.includes(value)),summary+': forbidden source/URL or identity data');
      assert.deepEqual(Object.keys(row).sort(),path===config?['links','revision']:['links'],summary+': exact public shape of private projection');
      assert.ok(Array.isArray(row.links)&&row.links.length<=4&&new Set(row.links).size===row.links.length&&
        row.links.every(code=>codes.includes(code)),summary+': bounded distinct approved codes');
      if(path===config)assert.ok(Number.isSafeInteger(row.revision)&&row.revision>=0,summary+': safe revision');
    }
    return {status:response.status,row};
  }
  const get=async(...args)=>(await req(...args)).row;
  const configure=(actor,revision,links,status=200,school=cedar)=>get(actor,config,status,{school,method:'PUT',payload:body(revision,links)});
  const effective=(actor,school=cedar)=>get(actor,root,200,{school});
  const settings=(school=cedar)=>get('configure',config,200,{school});
  const modulePath=key=>'/modules/'+key;
  const toggle=(key,enabled,expectedRevision,school=cedar)=>get('operator',modulePath(key),200,{school,method:'PUT',payload:{enabled,expectedRevision}});
  const flags=async(school,key)=>(await get('operator','/modules',200,{school})).find(row=>row.key===key);
  const assignCalendar=(method)=>req('operator',calendarRole,204,{method,payload:{subject:subject('reader')}});

  await req(null,root,401);
  await req(null,config,401);
  await req(null,config,401,{method:'PUT',payload:body(0,first)});
  for(const school of [cedar,willow]){
    assert.deepEqual(await flags(school,'workspace_quick_links'),{key:'workspace_quick_links',enabled:false,revision:0});
    await req('reader',root,403,{school});
    await req('configure',config,403,{school});
    await configure('configure',0,first,403,school);
    await req('reader',modulePath('workspace_quick_links'),403,{school,method:'PUT',payload:{enabled:true,expectedRevision:0}});
    await toggle('workspace_quick_links',true,0,school);
  }

  assert.deepEqual(await effective('reader'),{links:[]});
  assert.deepEqual(await effective('reader',willow),{links:[]});
  assert.deepEqual(await settings(),stored(0,[]));
  await req('configure',root,403);
  await req('configure',config,403,{school:willow});
  await configure('configure',0,first,403,willow);
  await req('academicManager',root,403,{school:willow});
  for(const actor of ['operator','learner']){
    await req(actor,root,403);
    await req(actor,config,403);
    await configure(actor,0,first,403);
  }
  for(const actor of ['reader','academicManager']){
    await req(actor,config,403);
    await configure(actor,0,first,403);
  }

  for(const payload of [
    body(0,[A,A]),body(0,[A,C,E,S,A]),body(0,['future_tool']),body(0,['https://synthetic.invalid/']),
    body(0,[{code:A,url:'https://synthetic.invalid/'}]),body(-1,[A]),body('0',[A]),body(9007199254740991,[A]),
    {expectedRevision:0,links:[null]},{expectedRevision:0,links:null},{links:[A]},
    {...body(0,[A]),title:'Custom'}, {...body(0,[A]),schoolId:willow},
  ])await req('configure',config,400,{method:'PUT',payload});
  await req('configure',config,400,{method:'PUT',wire:'{"expectedRevision":0.0,"links":["ACADEMIC_SETUP"]}'});
  await configure('configure',1,[],409);
  assert.deepEqual(await configure('configure',0,[]),stored(0,[])); // no row or audit on an empty default replay
  assert.deepEqual(await configure('configure',0,first),stored(1,first));
  assert.deepEqual(await effective('reader'),{links:first});
  assert.deepEqual(await effective('academicManager'),{links:[A]});
  assert.deepEqual(await effective('reader',willow),{links:[]});

  // Prove actual separately authorized source rows exist while the pin route never reveals their contents.
  const exams=await get('reader',sourceExams,200),calendar=await get('reader',sourceCalendar,200);
  assert.ok(exams.some(item=>item.id===id(5,1)&&item.title==='QA Private Exam Sentinel'));
  assert.ok(calendar.some(item=>item.id===id(5,2)&&item.title==='QA Private Calendar Sentinel'));
  await req('configure',sourceExams,403);
  await req('configure',sourceCalendar,403);
  await req('configure','/academic-years',403);
  await req('academicManager','/academic-years',403);
  await req('academicManager',sourceCalendar,403);
  await req('reader',sourceExams,403,{school:willow});
  // The family calendar succeeds for a linked learner without granting any staff pin/profile access.
  assert.ok((await get('learner','/my-calendar'+dates,200)).some(item=>item.id===id(5,2)));
  await req('learner',sourceCalendar,403);

  let release;
  const barrier=new Promise(resolve=>{release=resolve;});
  const racing=[0,1].map(()=>barrier.then(()=>req('configure',config,[200,409],{method:'PUT',payload:body(1,second)})));
  release();
  const responses=await Promise.all(racing);
  assert.deepEqual(responses.map(item=>item.status).sort(),[200,409],'one exact applied CAS and one stale writer');
  assert.deepEqual(responses.find(item=>item.status===200).row,stored(2,second));
  await configure('configure',1,second,409);
  assert.deepEqual(await configure('configure',2,second),stored(2,second));
  assert.deepEqual(await effective('reader'),{links:second});

  // Remove and restore only one source grant using the genuine independently signed role endpoint.
  await assignCalendar('DELETE');
  await req('reader',sourceCalendar,403);
  assert.deepEqual(await effective('reader'),{links:[A,E,C]});
  assert.deepEqual(await settings(),stored(2,second));
  await assignCalendar('PUT');
  assert.deepEqual(await effective('reader'),{links:second});

  assert.deepEqual(await flags(cedar,'exams'),{key:'exams',enabled:true,revision:0});
  assert.deepEqual(await flags(cedar,'calendar'),{key:'calendar',enabled:true,revision:0});
  await toggle('exams',false,0);
  await req('reader',sourceExams,403);
  assert.deepEqual(await effective('reader'),{links:[A,C,S]});
  await toggle('calendar',false,0);
  await req('reader',sourceCalendar,403);
  assert.deepEqual(await effective('reader'),{links:[A,C]});
  await toggle('exams',true,1);
  assert.deepEqual(await effective('reader'),{links:[A,E,C]});
  await toggle('calendar',true,1);
  assert.deepEqual(await effective('reader'),{links:second});
  assert.deepEqual(await settings(),stored(2,second));

  await toggle('workspace_quick_links',false,1);
  await req('reader',root,403);
  await req('configure',config,403);
  await configure('configure',2,second,403);
  assert.deepEqual(await effective('reader',willow),{links:[]});
  assert.ok((await get('reader',sourceExams,200)).some(item=>item.id===id(5,1)));
  assert.ok((await get('reader',sourceCalendar,200)).some(item=>item.id===id(5,2)));
  await toggle('workspace_quick_links',true,2);
  assert.deepEqual(await effective('reader'),{links:second});
  assert.deepEqual(await effective('academicManager'),{links:[A]});
  assert.deepEqual(await effective('reader',willow),{links:[]});
  assert.deepEqual(await settings(),stored(2,second));
});
