import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {sealClassAgenda,openClassAgenda} from '../lib/class-agenda-ticket.ts';
import {classHomeworkAgenda,exactHomeworkAgenda,mayReadHomeworkAgenda} from '../lib/class-homework-agenda-contracts.ts';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'8e6e483a-c7fb-49e0-880a-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const year={id:id(20),label:'Synthetic year',startsOn:'2026-10-01',endsOn:'2026-12-31'};
const cls={id:id(30),yearId:year.id,label:'Synthetic class',section:'A'};
const yearApi='/api/v1/schools/'+school.id+'/academic-years',classApi=yearApi+'/'+year.id+'/classes',agendaApi=classApi+'/'+cls.id+'/agenda';
const rosterApi=classApi+'/'+cls.id+'/students',homeworkApi=agendaApi+'/homework';
const rosterView='app/workspace/[schoolId]/academics/page.tsx';
const member='/api/v1/me/schools',origin='http://127.0.0.1:8080',token='synthetic-only';
const view='app/workspace/[schoolId]/academics/class-agenda/page.tsx';
const denied=new Error('Synthetic not found');
const from='2026-11-25',to='2026-11-30';

type HomeworkFixture={homeworkGrant?:string;membership?:(call:number)=>string[];homeworkReply?:(query:Record<string,string>)=>Response;
  legacyFailure?:boolean;current?:()=>string};
async function fixture({permission=true,tokenSchool=school.id,newActor=false,canReadRoster=false,homeworkGrant,membership,homeworkReply,legacyFailure,current}:{
  permission?:boolean;tokenSchool?:string;newActor?:boolean;canReadRoster?:boolean;
}&HomeworkFixture={}){
  const key=new Uint8Array(32).fill(37),sessionToken=newActor?'other-synthetic-session':token;
  const selection=await sealClassAgenda(key,token,{school:tokenSchool,year:year.id,cls:cls.id});
  const calls:{path:string;query:Record<string,string>}[]=[];
  let memberReads=0;
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+sessionToken);
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json([{...school,permissions:membership?.(++memberReads)??(permission?['academics.read',...(canReadRoster?['students.read']:[]),...(homeworkGrant?[homeworkGrant]:[])]:[])}]);
    if(path===yearApi)return Response.json([year]);
    if(path===classApi)return Response.json([cls]);
    if(path===rosterApi){
      assert.equal(canReadRoster,true);
      assert.deepEqual(query,{after:'',limit:'25'});
      return Response.json([{id:id(50),studentNumber:'SYNTHETIC-50',displayName:'Synthetic roster learner'}]);
    }
    if(path===homeworkApi){
      assert.ok(homeworkGrant||membership);assert.deepEqual(Object.keys(query).sort(),['from','to']);
      return homeworkReply?.(query)??Response.json({schoolId:school.id,yearId:year.id,classId:cls.id,...query,timezone:'Asia/Kolkata',
        items:[{id:id(55),title:'Synthetic published homework',dueOn:query.from}],truncated:false},{headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(path,agendaApi);
    if(legacyFailure)return new Response(null,{status:503});
    if(query.from==='2026-11-28'||query.from==='2026-12-29'){
      const expected={from:query.from,to:query.from==='2026-11-28'?'2026-11-28':'2026-12-31'};
      assert.deepEqual(query,expected);
      return Response.json({...expected,timezone:'Asia/Kolkata',calendar:{items:query.from==='2026-11-28'?
        [{id:id(55),title:'Synthetic class closure',kind:'CLOSURE',startsOn:'2026-11-26',endsOn:'2026-11-29'}]:[],truncated:false},
        exams:query.from==='2026-12-29'?{items:[],truncated:false}:null});
    }
    assert.deepEqual(query,{from,to});
    return Response.json({from,to,timezone:'Asia/Kolkata',calendar:{items:[],truncated:false},exams:null});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const read=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {items:'items',picker:'picker'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>current?.()??sessionToken,key:()=>key};
      if(path===resolve(web,'lib/class-agenda-ticket'))return {openClassAgenda,sealClassAgenda};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      read,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(query:Query){
    const page=load(resolve(web,view)) as {default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>};
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id}),
      searchParams:Promise.resolve({selection,...query})}));
  }
  async function renderRoster(query:Query){
    const page=load(resolve(web,rosterView)) as {default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>};
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query)}));
  }
  return {calls,render,renderRoster,selection};
}

function dateInput(html:string,name:string){
  const input=html.match(new RegExp('<input(?=[^>]*name="'+name+'")[^>]*>'))?.[0];
  assert.ok(input,name);
  return input;
}
const safeReads=[member,yearApi,classApi];

test('an invalid second date preserves the verified first value for correction without reading agenda results',async()=>{
  const f=await fixture();
  const html=await f.render({from,to:'not-a-date'});
  assert.match(dateInput(html,'from'),new RegExp('value="'+from+'"'));
  assert.doesNotMatch(dateInput(html,'from'),/aria-invalid="true"/);
  assert.match(dateInput(html,'to'),/aria-invalid="true"/);
  assert.doesNotMatch(dateInput(html,'to'),/value=/);
  assert.match(dateInput(html,'to'),/aria-describedby="agenda-range-error"/);
  assert.match(html,/id="agenda-range-error"[^>]*role="alert"/);
  assert.doesNotMatch(html,/not-a-date|Published calendar|Published exams/);
  assert.deepEqual(f.calls.map(({path})=>path),safeReads);
  const corrected=await f.render({from,to});
  assert.match(corrected,/No published calendar entries for these dates/);
  assert.match(corrected,/Exam information is unavailable/);
  assert.doesNotMatch(corrected,/aria-invalid="true"|agenda-range-error/);
  assert.deepEqual(f.calls.at(-1),{path:agendaApi,query:{from,to}});
});

test('missing, repeated or out-of-year start leaves a known finish in place, with only the start invalid',async()=>{
  for(const rejected of [undefined,[from,from],'2026-09-30']){
    const f=await fixture(),html=await f.render({from:rejected,to});
    assert.match(dateInput(html,'to'),new RegExp('value="'+to+'"'));
    assert.doesNotMatch(dateInput(html,'to'),/aria-invalid="true"/);
    assert.match(dateInput(html,'from'),/aria-invalid="true"/);
    assert.doesNotMatch(dateInput(html,'from'),/value=/);
    assert.match(dateInput(html,'from'),/aria-describedby="agenda-range-error"/);
    assert.deepEqual(f.calls.map(({path})=>path),safeReads);
  }
});

test('reversed and overlong ranges keep both dates for conscious correction, while initial form stays neutral',async()=>{
  const f=await fixture();
  for(const pair of [{from:to,to:from},{from:year.startsOn,to:'2026-11-01'}]){
    const html=await f.render(pair);
    for(const field of ['from','to'] as const){
      assert.match(dateInput(html,field),new RegExp('value="'+pair[field]+'"'));
      assert.match(dateInput(html,field),/aria-invalid="true"/);
      assert.match(dateInput(html,field),/aria-describedby="agenda-range-error"/);
    }
    assert.doesNotMatch(html,/Published calendar|Published exams/);
  }
  const html=await f.render({});
  assert.doesNotMatch(html,/aria-invalid="true"|agenda-range-error/);
  assert.deepEqual(f.calls.map(({path})=>path),[...safeReads,...safeReads,...safeReads]);
});

test('wrong school, actor and absent original permission cannot retain either field or read the known class',async()=>{
  for(const option of [{permission:false},{tokenSchool:id(9)},{newActor:true}]){
    const f=await fixture(option);
    await assert.rejects(f.render({from,to:'invalid'}),denied);
    assert.deepEqual(f.calls.map(({path})=>path),[member]);
  }
});


test('after selecting school-local dates the agenda can return directly to the same authorized roster',async()=>{
  const f=await fixture({canReadRoster:true});
  const roster=await f.renderRoster({year:year.id,class:cls.id});
  assert.match(roster,/Synthetic roster learner/);
  const originScoped='https://eduverse.test';
  const agenda=new URL(roster.match(/href="([^"]+)"[^>]*>Class agenda/)?.[1]??'',originScoped);
  assert.match(agenda.pathname,/academics\/class-agenda$/);
  const selection=agenda.searchParams.get('selection');
  assert.ok(selection);
  const preview=await f.render({selection,from,to});
  assert.match(dateInput(preview,'from'),new RegExp('value="'+from+'"'));
  assert.match(dateInput(preview,'to'),new RegExp('value="'+to+'"'));
  const returnHref=preview.match(/href="([^"]+)"[^>]*>Back to this class roster<[/]a>/)?.[1];
  assert.equal(returnHref,'/workspace/'+school.id+'/academics?year='+year.id+'&amp;class='+cls.id);
  assert.match(preview,/Back to classes in Synthetic year/);
  assert.doesNotMatch(preview,/Synthetic roster learner/);
  const target=new URL(returnHref!.replaceAll('&amp;','&'),originScoped);
  assert.deepEqual(Object.fromEntries(target.searchParams),{year:year.id,class:cls.id});
  assert.match(await f.renderRoster(Object.fromEntries(target.searchParams)),/Synthetic roster learner/);
  assert.deepEqual(f.calls.map(({path})=>path),[...safeReads,rosterApi,...safeReads,agendaApi,...safeReads,rosterApi]);
  const revoked=await fixture();
  assert.doesNotMatch(await revoked.render({from,to}),/Back to this class roster/);
  const noRoster=await revoked.renderRoster(Object.fromEntries(target.searchParams));
  assert.doesNotMatch(noRoster,/Synthetic roster learner/);
  assert.match(noRoster,/Your account does not have access to student records/);
  assert.deepEqual(revoked.calls.map(({path})=>path),[...safeReads,agendaApi,...safeReads]);
});

test('exact Day and clipped Week use the same authorized entry, and render different coverage states with no extra requests',async()=>{
  const f=await fixture();
  const day=await f.render({view:'day',on:'2026-11-28'});
  assert.match(day,/Day view/);
  assert.match(day,/Exam source not available for this workspace/);
  assert.match(day,/Synthetic class closure/);
  assert.match(day,/within these dates/);
  assert.doesNotMatch(day,/2026-11-26|2026-11-29|No published entries from these sources/);
  assert.deepEqual(f.calls.at(-1),{path:agendaApi,query:{from:'2026-11-28',to:'2026-11-28'}});
  const week=await f.render({view:'week',on:'2026-12-29'});
  assert.match(week,/Week view/);
  assert.match(week,/id="agenda-day-2026-12-31"/);
  assert.doesNotMatch(week,/id="agenda-day-2027-01-01"/);
  assert.equal(week.match(/No published entries from these sources/g)?.length,3);
  assert.deepEqual(f.calls.at(-1),{path:agendaApi,query:{from:'2026-12-29',to:'2026-12-31'}});
  assert.deepEqual(f.calls.map(({path})=>path),[...safeReads,agendaApi,...safeReads,agendaApi]);
});

test('mixed range and date-only modes, missing/repeated dates, and ambiguous views never read agenda data',async()=>{
  const f=await fixture();
  for(const query of [
    {view:'day',on:['2026-11-28','2026-11-29']},{view:'week',on:'2026-09-30'},{view:'day'},
    {view:'week',on:'2026-11-28',from,to},{on:'2026-11-28',from,to},
  ]){
    const html=await f.render(query);
    assert.match(html,/id="agenda-layout-error"/);
    assert.doesNotMatch(html,/id="agenda-day-week"/);
  }
  for(const view of [['week','day'],'agenda']){
    await assert.rejects(f.render({view,on:'2026-11-28'}),denied);
  }
  assert.deepEqual(f.calls.map(({path})=>path),Array.from({length:5},()=>safeReads).flat());
});

const homeworkRead='academics.assignments.read',homeworkManage='academics.assignments.manage',privateHeaders={'Cache-Control':'no-store'};
function homeworkBody(query:Record<string,string>,items:unknown[]=[]){
 return {schoolId:school.id,yearId:year.id,classId:cls.id,from:query.from,to:query.to,timezone:'Asia/Kolkata',items,truncated:false};
}
test('independent published homework contract keeps exact scope, closed item fields, unique order and truncation',()=>{
 const item={id:id(55),title:'Synthetic homework',dueOn:from},value=classHomeworkAgenda.parse(homeworkBody({from,to},[item]));
 assert.equal(mayReadHomeworkAgenda(['academics.read',homeworkRead]),true);assert.equal(mayReadHomeworkAgenda(['academics.read',homeworkManage]),true);
 assert.equal(mayReadHomeworkAgenda([homeworkRead]),false);assert.equal(mayReadHomeworkAgenda(['academics.read']),false);
 assert.equal(exactHomeworkAgenda(value,{school:school.id,year:year.id,cls:cls.id},{from,to},'Asia/Kolkata'),true);
 assert.equal(exactHomeworkAgenda(value,{school:id(2),year:year.id,cls:cls.id},{from,to}),false);
 for(const invalid of [
   {...value,items:[item,item]}, {...value,items:[{...item,instructions:'Hidden'}]}, {...value,items:[{...item,dueOn:'2026-12-01'}]},
   {...value,items:[{...item,id:id(56)},item]}, {...value,truncated:true}, {...value,timezone:'Asia/Kolkata\n'},
 ])assert.equal(classHomeworkAgenda.safeParse(invalid).success,false);
});
test('staff selected range/day/week adds separate homework due dates only for current existing intersection',async()=>{
 for(const grant of [homeworkRead,homeworkManage]){
   const f=await fixture({homeworkGrant:grant}),html=await f.render({from,to});
   assert.match(html,/Published homework due dates/);assert.match(html,/Synthetic published homework/);
   assert.match(html,/No published calendar entries/);assert.match(html,/Exam information is unavailable/);
   assert.deepEqual(f.calls.filter(c=>c.path===homeworkApi),[{path:homeworkApi,query:{from,to}}]);
 }
 const none=await fixture(),html=await none.render({from,to});assert.doesNotMatch(html,/Published homework due dates/);assert.ok(!none.calls.some(c=>c.path===homeworkApi));
 for(const [view,on,expected] of [['day','2026-11-28',{from:'2026-11-28',to:'2026-11-28'}],['week','2026-12-29',{from:'2026-12-29',to:'2026-12-31'}]] as const){
   const f=await fixture({homeworkGrant:homeworkRead}),html=await f.render({view,on});
   assert.match(html,/Published homework due dates/);assert.match(html,/This view includes published calendar events, closures and exams only/);
   assert.deepEqual(f.calls.filter(c=>c.path===homeworkApi),[{path:homeworkApi,query:expected}]);
 }
 const invalid=await fixture({homeworkGrant:homeworkRead});assert.doesNotMatch(await invalid.render({from,to:'bad'}),/Published homework due dates/);
 assert.ok(!invalid.calls.some(c=>c.path===homeworkApi));
});
test('authorized empty, limited, unavailable and independent legacy failure stay distinct',async()=>{
 const empty=await fixture({homeworkGrant:homeworkRead,homeworkReply:q=>Response.json(homeworkBody(q),{headers:privateHeaders})});
 assert.match(await empty.render({from,to}),/No published homework due dates/);
 const limited=await fixture({homeworkGrant:homeworkRead,homeworkReply:q=>Response.json({...homeworkBody(q,Array.from({length:50},(_,n)=>({id:id(n+100),title:'Published homework '+n,dueOn:q.from}))),truncated:true},{headers:privateHeaders})});
 assert.match(await limited.render({from,to}),/Only the first 50 published homework entries/);
 for(const reply of [
   (q:Record<string,string>)=>Response.json(homeworkBody(q)),
   (q:Record<string,string>)=>Response.json({...homeworkBody(q),schoolId:id(2)},{headers:privateHeaders}),
   (q:Record<string,string>)=>Response.json({...homeworkBody(q),timezone:'UTC'},{headers:privateHeaders}),
   (q:Record<string,string>)=>Response.json(homeworkBody(q,[{id:id(55),title:'Do not show',instructions:'Private',dueOn:q.from}]),{headers:privateHeaders}),
   (q:Record<string,string>)=>new Response(JSON.stringify(homeworkBody(q)).replace('"truncated":false','"truncated":false,"truncated":true'),{headers:{...privateHeaders,'Content-Type':'application/json'}}),
   (q:Record<string,string>)=>Response.json(homeworkBody(q),{status:206,headers:privateHeaders}),
   ()=>new Response(null,{status:403}),
 ]){
   const f=await fixture({homeworkGrant:homeworkRead,homeworkReply:reply}),html=await f.render({from,to});
   assert.match(html,/Homework due-date information is unavailable/);assert.match(html,/No published calendar entries/);
   assert.doesNotMatch(html,/No published homework due dates|Do not show/);
 }
 const legacy=await fixture({homeworkGrant:homeworkRead,legacyFailure:true});
 const html=await legacy.render({from,to});assert.match(html,/Calendar and exam information could not be loaded/);assert.match(html,/Synthetic published homework/);
 assert.doesNotMatch(html,/No source results are shown/);
});
test('late permission loss or bearer swap denies homework output without reusing old token',async()=>{
 const revoked=await fixture({homeworkGrant:homeworkRead,membership:n=>n<3?['academics.read',homeworkRead]:['academics.read']});
 const html=await revoked.render({from,to});assert.match(html,/Homework due-date information is unavailable/);assert.doesNotMatch(html,/Synthetic published homework/);
 const lost=await fixture({homeworkGrant:homeworkRead,membership:n=>n<3?['academics.read',homeworkRead]:[]});
 await assert.rejects(()=>lost.render({from,to}),denied);
 let actor=token;const swapped=await fixture({homeworkGrant:homeworkRead,current:()=>actor,homeworkReply:q=>{actor='new-session';return Response.json(homeworkBody(q),{headers:privateHeaders});}});
 await assert.rejects(()=>swapped.render({from,to}),denied);assert.equal(swapped.calls.at(-1)?.path,homeworkApi);
});
