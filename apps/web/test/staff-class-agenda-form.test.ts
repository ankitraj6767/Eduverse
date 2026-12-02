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

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'8e6e483a-c7fb-49e0-880a-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const year={id:id(20),label:'Synthetic year',startsOn:'2026-10-01',endsOn:'2026-12-31'};
const cls={id:id(30),yearId:year.id,label:'Synthetic class',section:'A'};
const yearApi='/api/v1/schools/'+school.id+'/academic-years',classApi=yearApi+'/'+year.id+'/classes',agendaApi=classApi+'/'+cls.id+'/agenda';
const rosterApi=classApi+'/'+cls.id+'/students';
const rosterView='app/workspace/[schoolId]/academics/page.tsx';
const member='/api/v1/me/schools',origin='http://127.0.0.1:8080',token='synthetic-only';
const view='app/workspace/[schoolId]/academics/class-agenda/page.tsx';
const denied=new Error('Synthetic not found');
const from='2026-11-25',to='2026-11-30';

async function fixture({permission=true,tokenSchool=school.id,newActor=false,canReadRoster=false}:{
  permission?:boolean;tokenSchool?:string;newActor?:boolean;canReadRoster?:boolean;
}={}){
  const key=new Uint8Array(32).fill(37),sessionToken=newActor?'other-synthetic-session':token;
  const selection=await sealClassAgenda(key,token,{school:tokenSchool,year:year.id,cls:cls.id});
  const calls:{path:string;query:Record<string,string>}[]=[];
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
    if(path===member)return Response.json([{...school,permissions:permission?['academics.read',...(canReadRoster?['students.read']:[])]:[]}]);
    if(path===yearApi)return Response.json([year]);
    if(path===classApi)return Response.json([cls]);
    if(path===rosterApi){
      assert.equal(canReadRoster,true);
      assert.deepEqual(query,{after:'',limit:'25'});
      return Response.json([{id:id(50),studentNumber:'SYNTHETIC-50',displayName:'Synthetic roster learner'}]);
    }
    assert.equal(path,agendaApi);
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
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>sessionToken,key:()=>key};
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
