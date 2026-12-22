import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import {openClassAgenda} from '../lib/class-agenda-ticket.ts';

const web = fileURLToPath(new URL('../',import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '142c13e0-4cbb-43a5-af49-' + String(n).padStart(12,'0');
const school = id(1), year = id(2), group = id(3), term = id(4), subject = id(5);
const assignment = {yearId:year,yearLabel:'2025–26',startsOn:'2025-07-01',endsOn:'2026-06-30',
  classId:group,label:'Grade 4',section:'A',attendanceAvailable:true,canMarkAttendance:false};
const path = '/api/v1/schools/' + school + '/academic-years';
const terms = path + '/' + year + '/classes/' + group + '/timetable-terms';
const periods = path + '/' + year + '/classes/' + group + '/terms/' + term + '/timetable';
const subjects = path + '/' + year + '/subjects';
const otherSchool = id(7);
const assignmentsPath=(tenant:string)=>'/api/v1/schools/'+tenant+'/my-classes';
const actor = 'synthetic-authorized-session';
const agendaKey = new Uint8Array(32).fill(23);
const noAccess = new Error('Synthetic not-found'), signIn = new Error('Synthetic sign-in redirect');
const notice = /Scheduling unavailable: subject options could not be loaded/;

type TimetableQuery = {year?:string;class?:string;term?:string;view?:string};
type ClassChoice = {id:string;yearId:string;label:string;section:string};
function fixture({ mode='manage', subjectResult, periodStatus=200, periodResult, termWindow, renderEditor=false,
  classChoices, classStatus=200, assignmentAvailable=true, termResult, otherMembership=false, assignmentResponse }: {
  mode?: 'manage' | 'read' | 'assigned',
  subjectResult?: number | object[] | Error,
  periodStatus?: number,
  periodResult?: () => Response,
  termWindow?: { startsOn: string; endsOn: string },
  renderEditor?: boolean,
  classChoices?: ClassChoice[],
  classStatus?: number,
  assignmentAvailable?: boolean,
  otherMembership?: boolean,
  assignmentResponse?: (tenant:string)=>Response,
  termResult?: number | object[] | (()=>object[]),
} = {}) {
  const calls: string[] = [];
  const modules = new Map<string,Record<string,unknown>>();
  const unexpected = () => {throw Error('Unexpected capability, token or link');};
  function responder(payload: object){ return Response.json(payload); }
  const fetchFixture:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL); assert.equal(input.origin,'http://127.0.0.1:8080');
    assert.equal(init?.cache,'no-store'); assert.equal(init?.method,'GET');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    const url=input.pathname; calls.push(url);
    if(url==='/api/v1/me/schools')return responder([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:mode==='manage'?['academics.read','academics.manage']:mode==='read'?['academics.read']:[]},
      ...(otherMembership?[{id:otherSchool,slug:'secondary-school',displayName:'Secondary school',permissions:[]}]:[])]);
    for(const tenant of [school,otherSchool]){
      if(url===assignmentsPath(tenant)){
        assert.equal(mode,'assigned');
        return assignmentResponse?.(tenant)??responder(assignmentAvailable?[assignment]:[]);
      }
    }
    if(url===terms.replace(school,otherSchool))
      return responder([{id:term,label:'Secondary term',startsOn:'2025-07-01',endsOn:'2025-10-01'}]);
    if(url===periods.replace(school,otherSchool))
      return responder([{id:id(6),subjectId:subject,subjectCode:'ART',subjectLabel:'Secondary arts',
        weekday:2,startsAt:'08:00',endsAt:'09:00',room:'Secondary room'}]);
    if(url===path)return responder([{id:year,label:'2025–26',startsOn:'2025-07-01',endsOn:'2026-06-30'}]);
    if(url===path+'/'+year+'/classes')return classStatus===200
      ? responder(classChoices??[{id:group,yearId:year,label:'Grade 4',section:'A'}])
      : new Response(null,{status:classStatus});
    if(url===terms)return typeof termResult==='number'?new Response(null,{status:termResult}):
      responder(typeof termResult==='function'?termResult():
        termResult??[{id:term,label:'Autumn term',startsOn:'2025-07-01',endsOn:'2025-10-01',...termWindow}]);
    if(url===path+'/'+year+'/terms')return responder([]);

    if(url===periods)return periodResult ? periodResult() : periodStatus!==200 ? new Response(null,{status:periodStatus}) : responder([
      {id:id(6),subjectId:subject,subjectCode:'MATH',subjectLabel:'Mathematics',weekday:2,startsAt:'08:00',endsAt:'09:00',room:'Room 4'},
    ]);
    assert.equal(url,subjects);assert.equal(mode,'manage');
    if(subjectResult instanceof Error)throw subjectResult;
    if(typeof subjectResult==='number')return new Response(null,{status:subjectResult});
    return responder(subjectResult??[{id:subject,code:'MATH',label:'Mathematics'}]);
  };

  // Actual page and exact protected read pipeline; Next request/session and
  // independent optional workflow components are test stand-ins.
  function load(file:string):Record<string,unknown> {
    const cached=modules.get(file);if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const module={exports:{}}; modules.set(file,module.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(to:string)=>{assert.equal(to,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}: {children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('.module.css'))return {sheet:'sheet',heading:'heading',controls:'controls',tableScroll:'tableScroll',periods:'periods',incomplete:'incomplete'};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>{assert.notEqual(mode,'assigned');return agendaKey;}};
      if(path===resolve(web,'lib/teacher-substitution-capability-api'))return {getTeacherSubstitutionCapabilities:unexpected};
      if(path===resolve(web,'lib/staff-substitution-contracts'))return {staffSubstitutionPath:unexpected};
      if(path===resolve(web,'lib/dated-lesson-plan-contracts'))return {canDiscoverLessonPlan:()=>false,lessonPlanPath:unexpected};
      if(path===resolve(web,'lib/dated-lesson-plan-ticket'))return {sealLessonSelection:unexpected};
      if(!renderEditor && path===resolve(web,'app/workspace/[schoolId]/timetable/form'))return {
        PeriodForm:()=>createElement('form',{'aria-label':'Synthetic period editor'}),
      };
      if(path===resolve(web,'app/workspace/[schoolId]/timetable/actions'))return {schedulePeriod:unexpected};
      if(path===resolve(web,'app/workspace/[schoolId]/curriculum/actions'))return {saveCurriculum:unexpected,prepareCurriculum:unexpected};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const page=load(resolve(web,'app/workspace/[schoolId]/timetable/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<TimetableQuery>})=>Promise<ReactNode>;
  };
  return { calls, async renderCurriculum(tenant:string, year:string) {
    const curriculum=load(resolve(web,'app/workspace/[schoolId]/curriculum/page.tsx')) as typeof page;
    return renderToStaticMarkup(await curriculum.default({params:Promise.resolve({schoolId:tenant}),
      searchParams:Promise.resolve({year})}));
  }, async render(tenant=school, query:TimetableQuery={year,class:group,term}) {
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:tenant}),
      searchParams:Promise.resolve(query)}));
  }};
}

test('typed scheduling subject outage preserves the exact weekly timetable and shows one notice without the editor',async()=>{
  const f=fixture({subjectResult:503});
  const html=await f.render();
  assert.match(html,/Periods for Autumn term/);
  assert.match(html,/Mathematics/);assert.match(html,/Room 4/);
  assert.equal((html.match(/role="status">Scheduling unavailable:/g)??[]).length,1);
  assert.match(html,notice);
  assert.doesNotMatch(html,/Synthetic period editor|No subjects to schedule/);
  for(const read of [subjects,periods])assert.equal(f.calls.filter(url=>url===read).length,1);
});

test('successful subject lists retain the existing enabled and known-empty scheduling states',async()=>{
  assert.match(await fixture().render(),/Synthetic period editor/);
  const empty=await fixture({subjectResult:[]}).render();
  assert.match(empty,/No subjects to schedule/);
  assert.doesNotMatch(empty,notice);
});

test('read-only academic and assigned views never fetch editor subjects',async()=>{
  for(const mode of ['read','assigned'] as const){
    const f=fixture({mode,subjectResult:503});
    const html=await f.render();
    assert.match(html,/Mathematics/);
    assert.doesNotMatch(html,/Synthetic period editor|Scheduling unavailable/);
    assert.ok(!f.calls.includes(subjects));
  }
});

test('the selected academic class alone gets an encrypted agenda handoff for this signed school and actor',async()=>{
  const f=fixture({mode:'read'});
  const html=await f.render();
  const href=html.match(/href="([^"]+)"[^>]*>Check this class’s calendar and exams<\/a>/)?.[1];
  assert.ok(href);
  assert.ok(!href.includes(group)&&!href.includes(term));
  const url=new URL(href,'https://synthetic.test');
  assert.equal(url.pathname,'/workspace/'+school+'/academics/class-agenda');
  assert.deepEqual([...url.searchParams.keys()],['selection']);
  const selection=url.searchParams.get('selection');
  assert.ok(selection);
  assert.deepEqual(await openClassAgenda(agendaKey,actor,school,selection),{school,year,cls:group});
  assert.equal(await openClassAgenda(agendaKey,actor,otherSchool,selection),null);
  assert.equal(await openClassAgenda(agendaKey,'another-synthetic-actor',school,selection),null);
  assert.deepEqual(f.calls,['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods]);
  for(const query of [{year},{year,class:id(90)},{year,class:group,term,view:'print'}]){
    assert.doesNotMatch(await fixture({mode:'read'}).render(school,query),/Check this class’s calendar and exams/);
  }
  assert.doesNotMatch(await fixture({mode:'assigned'}).render(),/Check this class’s calendar and exams/);
});

test('scope, auth, malformed subjects and period failures are not downgraded',async()=>{
  const foreign=fixture({subjectResult:503});
  await assert.rejects(foreign.render(id(99)),(error)=>error===noAccess);
  assert.deepEqual(foreign.calls,['/api/v1/me/schools']);
  for(const status of [401,403,404,429]){
    await assert.rejects(fixture({subjectResult:status}).render(),
      (error)=>status===401?error===signIn:[403,404].includes(status)?error===noAccess:(error as {status?:number}).status===status);
  }
  const fault=new Error('Unknown subject adapter error');
  await assert.rejects(fixture({subjectResult:fault}).render(),(error)=>error===fault);
  await assert.rejects(fixture({subjectResult:[{id:'bad'}]}).render(),{name:'ZodError'});
  for (const status of [401,403,404]) {
    await assert.rejects(fixture({periodStatus:status}).render(),status===401?signIn:noAccess);
  }
  await assert.rejects(fixture({periodStatus:500}).render(),{status:500});
});

test('a school-wide timetable never schedules from a partial read and retries only the exact selected term',async()=>{
  const row={id:id(6),subjectId:subject,subjectCode:'MATH',subjectLabel:'Mathematics',
    weekday:2,startsAt:'08:00',endsAt:'09:00',room:'Room 4'};
  const expected=['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods,subjects];
  for(const bad of [
    ()=>Response.json([row],{status:202}),
    ()=>Response.json([row],{status:206}),
    ()=>Response.json([row],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>Response.json([row,row]),
    ()=>new Response(null,{status:503}),
    ()=>new Response(null,{status:429}),
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
  ]){
    let reads=0;
    const f=fixture({periodResult:()=>++reads===1?bad():Response.json([row])});
    const html=await f.render();
    assert.match(html,/Weekly timetable could not be verified/);
    assert.doesNotMatch(html,/Mathematics|Room 4|<table|No weekly periods|Open print view|Check proposed class time|Synthetic period editor/);
    const retry=html.match(/href="([^"]+)">Retry this weekly timetable<[/]a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),'https://synthetic.test');
    assert.equal(target.pathname,'/workspace/'+school+'/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams),{year,class:group,term});
    assert.deepEqual(f.calls.splice(0),expected.slice(0,-1));
    const verified=await f.render(school,Object.fromEntries(target.searchParams));
    assert.match(verified,/Mathematics/);
    assert.match(verified,/Synthetic period editor/);
    assert.doesNotMatch(verified,/Retry this weekly timetable/);
    assert.deepEqual(f.calls,expected);
  }

  const read=fixture({mode:'read',periodResult:()=>Response.json([row],{status:206})});
  assert.match(await read.render(),/Retry this weekly timetable/);
  assert.deepEqual(read.calls,expected.slice(0,-1));
  const capped=fixture({periodResult:()=>Response.json(Array.from({length:500},(_,i)=>({...row,id:id(100+i)})))});
  const cappedView=await capped.render();
  assert.match(cappedView,/Showing the first 500 periods for this term/);
  assert.doesNotMatch(cappedView,/Open print view|Retry this weekly timetable/);
});

function weekdayOptions(html:string){
  const select=html.match(/<select[^>]*id="period-weekday"[^>]*>([\s\S]*?)<\/select>/);
  assert.ok(select,'real schedule form weekday select');
  return Array.from(select[1]!.matchAll(/<option value="([1-7])">([^<]+)<\/option>/g),([,value,label])=>[Number(value),label]);
}

test('the real schedule form offers only weekday occurrences in the exact inclusive selected term',async()=>{
  const range={startsOn:'2025-10-03',endsOn:'2025-10-06'}; // Friday through Monday
  const short=fixture({termWindow:range,renderEditor:true});
  const html=await short.render();
  assert.deepEqual(weekdayOptions(html),[[1,'Monday'],[5,'Friday'],[6,'Saturday'],[7,'Sunday']]);
  assert.match(html,/aria-describedby="period-weekday-window"/);
  assert.match(html,/Only weekdays that occur in this term are available/);
  // This is a form affordance only: the already-read timetable is not rewritten.
  assert.match(html,/<td>Tuesday<\/td>/);
  assert.equal(short.calls.filter(url=>url===terms).length,1);
  assert.equal(short.calls.filter(url=>url===periods).length,1);
  assert.equal(short.calls.filter(url=>url===subjects).length,1);

  const singleton={startsOn:'2025-10-05',endsOn:'2025-10-05'};
  assert.deepEqual(weekdayOptions(await fixture({termWindow:singleton,renderEditor:true}).render()),[[7,'Sunday']]);
  const fullWeek={startsOn:range.startsOn,endsOn:'2025-10-09'};
  const full=await fixture({termWindow:fullWeek,renderEditor:true}).render();
  assert.deepEqual(weekdayOptions(full).map(([value])=>value),[1,2,3,4,5,6,7]);
  assert.doesNotMatch(full,/period-weekday-window/);

  const reader=await fixture({mode:'assigned',termWindow:range,renderEditor:true}).render();
  assert.doesNotMatch(reader,/id="period-weekday"|period-weekday-window/);
});


test('a missing selected class in a freshly verified school-wide year only offers its exact class chooser',async()=>{
  const surviving={id:id(50),yearId:year,label:'Synthetic currently available class',section:'B'};
  const classRead=path+'/'+year+'/classes',memberRead='/api/v1/me/schools';
  const base='/workspace/'+school+'/timetable';
  for(const mode of ['read','manage'] as const){
    const f=fixture({mode,classChoices:[surviving]});
    const unavailable=await f.render();
    assert.match(unavailable,/<h2[^>]*>Selected class unavailable<[/]h2>/);
    assert.doesNotMatch(unavailable,/Autumn term|Room 4|Grade 4|Synthetic currently available class|No weekly periods|Schedule a period|Synthetic period editor/);
    assert.ok(!unavailable.includes(group)&&!unavailable.includes(term),'do not carry an unavailable class or term');
    const found=unavailable.match(/href="([^"]+)">Choose a class for this year<[/]a>/)?.[1];
    assert.ok(found);
    const target=new URL(found,'https://eduverse.example');
    assert.equal(target.pathname,base);
    assert.deepEqual(Object.fromEntries(target.searchParams),{year});
    assert.deepEqual(f.calls,[memberRead,path,classRead]);

    const chooser=await f.render(school,Object.fromEntries(target.searchParams));
    assert.match(chooser,/Select a class/);
    assert.match(chooser,new RegExp('class='+surviving.id));
    assert.doesNotMatch(chooser,/Selected class unavailable|Autumn term|Room 4|Synthetic period editor/);
    assert.deepEqual(f.calls,[memberRead,path,classRead,memberRead,path,classRead]);
  }
  const empty=fixture({classChoices:[]});
  assert.match(await empty.render(),/Selected class unavailable/);
  assert.match(await empty.render(school,{year}),/No classes are available in this academic year/);
});

test('unlisted classes outside an independently verified year and class list keep the existing hard refusals',async()=>{
  const memberRead='/api/v1/me/schools',classRead=path+'/'+year+'/classes';
  const noYear=fixture();
  await assert.rejects(noYear.render(school,{year:id(51),class:group,term}),noAccess);
  assert.deepEqual(noYear.calls,[memberRead,path]);
  const forged=fixture();
  await assert.rejects(forged.render(school,{year,class:'invalid',term}),noAccess);
  assert.deepEqual(forged.calls,[memberRead]);
  for(const assignmentAvailable of [false,true]){
    const narrowed=fixture({mode:'assigned',assignmentAvailable});
    await assert.rejects(narrowed.render(school,{year,class:id(52),term}),noAccess);
    assert.deepEqual(narrowed.calls,[memberRead,assignmentsPath(school)]);
  }
  for(const [status,reason] of [[401,signIn],[403,noAccess],[404,noAccess],[503,{status:503}]] as const){
    const refused=fixture({classStatus:status});
    await assert.rejects(refused.render(),reason);
    assert.deepEqual(refused.calls,[memberRead,path,classRead]);
  }
});


test('an academic manager can reach the existing first term form for the exact empty timetable year',async()=>{
  const f=fixture({termResult:[]});
  const html=await f.render(school,{year,class:group});
  assert.match(html,/No academic terms are available for this class/);
  assert.doesNotMatch(html,/Weekly timetable periods|Synthetic period editor/);
  const memberRead='/api/v1/me/schools';
  assert.deepEqual(f.calls,[memberRead,path,path+'/'+year+'/classes',terms]);
  const href=html.match(/href="([^"]+)"[^>]*>Open curriculum to add a term<[/]a>/)?.[1];
  assert.ok(href,'reachable first-term setup');
  const target=new URL(href,'https://eduverse.example');
  assert.equal(target.pathname,'/workspace/'+school+'/curriculum');
  assert.deepEqual([...target.searchParams], [['year',year]]);
  const destination=await f.renderCurriculum(school,target.searchParams.get('year')!);
  assert.match(destination,/<form[^>]+aria-label="New term"/);
  assert.match(destination,/<input[^>]+id="term-start"[^>]+min="2025-07-01"[^>]+max="2026-06-30"/);
  assert.deepEqual(f.calls,[memberRead,path,path+'/'+year+'/classes',terms,
    memberRead,path,path+'/'+year+'/terms',subjects]);
});

test('term setup continuation is absent for read-only, assigned, nonempty, denied or unverified timetables',async()=>{
  const guidance=/Open curriculum to add a term/;
  for(const mode of ['read','assigned'] as const) {
    const f=fixture({mode,termResult:[]});
    const html=await f.render(school,{year,class:group});
    assert.match(html,/No academic terms are available for this class/);
    assert.doesNotMatch(html,guidance);
    assert.ok(!f.calls.includes(subjects));
  }
  assert.doesNotMatch(await fixture().render(school,{year,class:group}),guidance);
  for(const [status,reason] of [[401,signIn],[403,noAccess],[404,noAccess],[503,{status:503}]] as const) {
    const f=fixture({termResult:status});
    await assert.rejects(f.render(school,{year,class:group}),reason);
    assert.ok(!f.calls.includes(subjects));
  }
});


test('the exact selected class and term open a semantic printable view without scheduling or secondary reads',async()=>{
  const query={year,class:group,term};
  const f=fixture({mode:'manage'});
  const regular=await f.render(school,query);
  const anchor=regular.match(/<a[^>]*href="([^"]+)"[^>]*>Open print view<\/a>/);
  assert.ok(anchor);
  const href=new URL(anchor[1].replaceAll('&amp;','&'),'https://synthetic.test');
  assert.equal(href.pathname,'/workspace/'+school+'/timetable');
  assert.deepEqual(Object.fromEntries(href.searchParams),{...query,view:'print'});
  const print=fixture({mode:'manage',subjectResult:new Error('subject options must not be read')});
  const html=await print.render(school,{...query,view:'print'});
  assert.match(html,/<h1>Weekly class timetable<\/h1>/);
  assert.match(html,/<caption>Recurring periods for Autumn term · Grade 4 · Section A<\/caption>/);
  assert.match(html,/<th scope="row">Tuesday<\/th>/);
  assert.match(html,/dateTime="08:00">08:00<\/time>/);
  assert.match(html,/MATH · Mathematics/);
  assert.match(html,/Not a publication or a dated schedule/);
  assert.match(html,/Print this class timetable/);
  assert.doesNotMatch(html,/Synthetic period editor|Check proposed class time|Dated cover|Dated planning|<form/);
  assert.deepEqual(print.calls,['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods]);
});

test('assigned staff may print only the selected authorized class; stale or ambiguous selectors never print',async()=>{
  const exact={year,class:group,term,view:'print'};
  const assigned=fixture({mode:'assigned'});
  assert.match(await assigned.render(school,exact),/Print this class timetable/);
  assert.deepEqual(assigned.calls,['/api/v1/me/schools',assignmentsPath(school),terms,periods]);
  for(const query of [{...exact,class:id(83)},{...exact,term:id(88)},{year,class:group,view:'print'},
    {...exact,weekday:'1'},{...exact,view:'anything'}]){
    const bad=fixture();
    await assert.rejects(bad.render(school,query),noAccess);
    assert.ok(!bad.calls.includes(periods));
  }
  const revoked=fixture({mode:'assigned',assignmentAvailable:false});
  await assert.rejects(revoked.render(school,exact),noAccess);
  assert.ok(!revoked.calls.includes(periods));
  const duplicate=fixture({mode:'assigned'});
  await assert.rejects(duplicate.render(school,{...exact,term:[term,term]} as unknown as TimetableQuery),noAccess);
  assert.ok(!duplicate.calls.includes(periods));
});

test('unverified, duplicate, capped, incomplete or unavailable periods do not create a printable partial timetable',async()=>{
  const exact={year,class:group,term,view:'print'};
  const row={id:id(6),subjectId:subject,subjectCode:'MATH',subjectLabel:'Mathematics',weekday:2,startsAt:'08:00',endsAt:'09:00',room:'Room 4'};
  const rows=Array.from({length:500},(_,i)=>({...row,id:id(i+6)}));
  for(const response of [
    ()=>Response.json([row],{status:206}),
    ()=>Response.json([row],{status:202}),
    ()=>Response.json([row],{headers:{'content-range':'bytes 0-199/400'}}),
    ()=>Response.json([row,row]),
    ()=>Response.json([{...row,id:id(63)},row]),
    ()=>Response.json(rows),
    ()=>Response.json([{...row,subjectLabel:null}]),
    ()=>new Response('not json'),
    ()=>new Response(null,{status:503}),
  ]){
    const f=fixture({periodResult:response});
    const html=await f.render(school,exact);
    assert.match(html,/Complete timetable unavailable/);
    assert.match(html,/Check this timetable again/);
    assert.doesNotMatch(html,/Mathematics|Print this class timetable|<table/);
    assert.deepEqual(f.calls,['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods]);
  }
  const empty=fixture({periodResult:()=>Response.json([])});
  const html=await empty.render(school,exact);
  assert.match(html,/No weekly periods are scheduled for this exact term and class/);
  assert.doesNotMatch(html,/Check this timetable again|Print this class timetable/);
});

test('interrupted print and school-wide reads preserve a single exact manual retry',async()=>{
  const exact={year,class:group,term,view:'print'};
  const socket=()=>new TypeError('Synthetic read interruption',{cause:Object.assign(new Error('synthetic socket'),{code:'UND_ERR_SOCKET'})});
  for(const periodResult of [
    ()=>{throw socket();},
    ()=>new Response(new ReadableStream({start(controller){controller.error(socket());}}),{status:200}),
    ()=>new Response(null,{status:429,headers:{'retry-after':'15'}}),
  ]){
    const f=fixture({periodResult});
    const html=await f.render(school,exact);
    assert.match(html,/Complete timetable unavailable/);
    const retry=html.match(/<a[^>]*href="([^"]+)"[^>]*>Check this timetable again<\/a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),'https://synthetic.test');
    assert.equal(target.pathname,'/workspace/'+school+'/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams),exact);
    assert.doesNotMatch(html,/Mathematics|Print this class timetable|<table/);
    assert.deepEqual(f.calls,['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods]);
  }
  const brokenConfiguration=new TypeError('Synthetic configuration failure',{cause:{code:'ERR_INVALID_URL'}});
  await assert.rejects(fixture({periodResult:()=>{throw brokenConfiguration;}}).render(school,exact),
    (error:unknown)=>error===brokenConfiguration);
  const ordinary={year,class:group,term};
  for(const mode of ['manage','read'] as const){
    let restored=false;
    const f=fixture({mode,periodResult:()=>{
      if(!restored)throw socket();
      return Response.json([{id:id(6),subjectId:subject,subjectCode:'MATH',subjectLabel:'Mathematics',
        weekday:2,startsAt:'08:00',endsAt:'09:00',room:'Room 4'}]);
    }});
    const reads=['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods];
    const unavailable=await f.render(school,ordinary);
    assert.match(unavailable,/Weekly timetable could not be verified/);
    assert.doesNotMatch(unavailable,/Mathematics|Room 4|<table|No weekly periods|Open print view|Synthetic period editor/);
    const retries=[...unavailable.matchAll(/href="([^"]+)">Retry this weekly timetable<[/]a>/g)];
    assert.equal(retries.length,1);
    const target=new URL(retries[0][1].replaceAll('&amp;','&'),'https://synthetic.test');
    assert.equal(target.pathname,'/workspace/'+school+'/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams),ordinary);
    assert.deepEqual(f.calls,reads);
    restored=true;
    const available=await f.render(school,Object.fromEntries(target.searchParams));
    assert.match(available,/Mathematics/);
    assert.doesNotMatch(available,/Retry this weekly timetable/);
    if(mode==='manage')assert.match(available,/Synthetic period editor/);
    else assert.doesNotMatch(available,/Synthetic period editor/);
    assert.deepEqual(f.calls,[...reads,...reads,...(mode==='manage'?[subjects]:[])]);
  }
  await assert.rejects(fixture({periodResult:()=>{throw brokenConfiguration;}}).render(school,ordinary),
    (error:unknown)=>error===brokenConfiguration);
});

test('print retry does not mask authentication redirects, forbidden reads or missing scopes',async()=>{
  const exact={year,class:group,term,view:'print'};
  for(const [periodStatus,expected] of [[401,signIn],[403,noAccess],[404,noAccess]] as const){
    const f=fixture({periodStatus});
    await assert.rejects(f.render(school,exact),(error:unknown)=>error===expected);
    assert.deepEqual(f.calls,['/api/v1/me/schools',path,path+'/'+year+'/classes',terms,periods]);
  }
});

test('ordinary assigned weekly view rejects incomplete responses and reopens only the exact same authorized term', async () => {
  const exact = { year, class: group, term };
  const validPeriod = {
    id: id(6), subjectId: subject, subjectCode: 'MATH', subjectLabel: 'Mathematics',
    weekday: 2, startsAt: '08:00', endsAt: '09:00', room: 'Room 4',
  };
  const reads = ['/api/v1/me/schools', assignmentsPath(school), terms, periods];
  for (const incomplete of [
    () => Response.json([], { status: 206 }),
    () => Response.json([validPeriod], { headers: { 'Content-Range': 'items 0-0/2' } }),
  ]) {
    let ready = false;
    const app = fixture({
      mode: 'assigned',
      periodResult: () => ready ? Response.json([validPeriod]) : incomplete(),
    });
    const html = await app.render(school, exact);
    assert.match(html, /Assigned weekly timetable could not be verified/);
    assert.doesNotMatch(html, /Mathematics|Room 4|<table|No weekly periods|Open print view|Choose a cover date|Schedule a period/);
    assert.deepEqual(app.calls, reads);
    const retry = html.match(/href="([^"]+)">Retry this weekly timetable<[/]a>/)?.[1];
    assert.ok(retry);
    const target = new URL(retry.replaceAll('&amp;', '&'), 'https://synthetic.test');
    assert.equal(target.pathname, '/workspace/' + school + '/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams), exact);

    ready = true;
    assert.deepEqual(app.calls, reads);
    const verified = await app.render(school, Object.fromEntries(target.searchParams));
    assert.match(verified, /Weekly timetable periods/);
    assert.match(verified, /Mathematics/);
    assert.doesNotMatch(verified, /Retry this weekly timetable|Schedule a period/);
    assert.deepEqual(app.calls, [...reads, ...reads]);
  }

  const revoked = fixture({ mode: 'assigned', assignmentAvailable: false });
  await assert.rejects(revoked.render(school, exact), (error: unknown) => error === noAccess);
  assert.deepEqual(revoked.calls, ['/api/v1/me/schools',assignmentsPath(school)]);
  for (const [periodStatus, expected] of [[401, signIn], [403, noAccess], [404, noAccess]] as const) {
    const denied = fixture({ mode: 'assigned', periodStatus });
    await assert.rejects(denied.render(school, exact), (error: unknown) => error === expected);
    assert.deepEqual(denied.calls, reads);
  }
});


test('an incomplete assignment list hides the old timetable after a two-school switch and keeps one exact retry', async () => {
  const exact={year,class:group,term};
  for(const response of [{status:202},{status:206},{status:200,headers:{'Content-Range':'items 0-0/2'}}]){
    let fresh=false;
    const f=fixture({mode:'assigned',otherMembership:true,assignmentResponse:tenant=>Response.json(
      tenant===school?[assignment]:[{...assignment,label:fresh?'Verified secondary assignment':'Unverified secondary assignment'}],
      tenant===school||fresh?{}:response)});
    assert.match(await f.render(school,exact),/Mathematics/);
    f.calls.length=0;
    const unavailable=await f.render(otherSchool,exact);
    assert.match(unavailable,/Class assignments could not be verified/);
    assert.doesNotMatch(unavailable,/Unverified secondary assignment|Mathematics|Secondary arts|No weekly periods|Open print view/);
    const retry=unavailable.match(/href="([^"]+)">Retry this timetable<[/]a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),'https://synthetic.test');
    assert.equal(target.pathname,'/workspace/'+otherSchool+'/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams),exact);
    assert.deepEqual(f.calls,['/api/v1/me/schools',assignmentsPath(otherSchool)]);
    fresh=true;
    f.calls.length=0;
    const verified=await f.render(otherSchool,Object.fromEntries(target.searchParams));
    assert.match(verified,/Verified secondary assignment/);
    assert.match(verified,/Secondary arts/);
    assert.doesNotMatch(verified,/Mathematics|Class assignments could not be verified/);
    assert.deepEqual(f.calls,['/api/v1/me/schools',assignmentsPath(otherSchool),
      terms.replace(school,otherSchool),periods.replace(school,otherSchool)]);
  }
});

test('complete assigned responses still support the exact second school, and a known empty or denied access never falls back', async () => {
  const exact={year,class:group,term};
  const f=fixture({mode:'assigned',otherMembership:true,assignmentResponse:tenant=>Response.json(
    [{...assignment,label:tenant===school?'Grade 4':'Secondary assignment'}])});
  const available=await f.render(otherSchool,exact);
  assert.match(available,/Secondary assignment/);assert.match(available,/Secondary arts/);
  assert.doesNotMatch(available,/Mathematics|Class assignments could not be verified/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',assignmentsPath(otherSchool),
    terms.replace(school,otherSchool),periods.replace(school,otherSchool)]);
  for(const response of [Response.json([]),new Response(null,{status:403})]){
    const denied=fixture({mode:'assigned',otherMembership:true,assignmentResponse:()=>response});
    await assert.rejects(denied.render(otherSchool,exact),(error)=>error===noAccess);
    assert.deepEqual(denied.calls,['/api/v1/me/schools',assignmentsPath(otherSchool)]);
  }
});

test('assignment verification also blocks printing but maintains the exact scoped manual print retry', async () => {
  const f=fixture({mode:'assigned',assignmentResponse:()=>Response.json([assignment],{status:206})});
  const unavailable=await f.render(school,{year,class:group,term,view:'print'});
  assert.match(unavailable,/Class assignments could not be verified/);
  assert.doesNotMatch(unavailable,/Print this class timetable|Mathematics|No weekly periods/);
  assert.ok(unavailable.includes('/workspace/'+school+'/timetable?year='+year+'&amp;class='+group+'&amp;term='+term+'&amp;view=print'));
  assert.deepEqual(f.calls,['/api/v1/me/schools',assignmentsPath(school)]);
});

test('the exact staff term must be unique before reading periods or offering scheduling or print',async()=>{
  const first={id:term,label:'Autumn term',startsOn:'2025-07-01',endsOn:'2025-10-01'};
  const duplicate={...first,label:'Conflicting shorter term',endsOn:'2025-08-01'};
  for(const [mode,view,alternate] of [
    ['manage',undefined,duplicate],
    ['read','print',{...duplicate,id:term.toUpperCase()}],
    ['assigned',undefined,{...duplicate,id:term.toUpperCase()}],
  ] as const){
    let verified=false;
    const f=fixture({mode,termResult:()=>verified?[first]:[first,alternate]});
    const query={year,class:group,term,...(view?{view}:{})};
    const reads=['/api/v1/me/schools',...(mode==='assigned'?[assignmentsPath(school)]:[path,path+'/'+year+'/classes']),terms];
    const html=await f.render(school,query);
    assert.match(html,/Selected timetable term could not be verified/);
    assert.doesNotMatch(html,/Autumn term|Conflicting shorter term|Mathematics|Room 4|<table|No weekly periods|Open print view|Print this class timetable|Schedule a period|Synthetic period editor/);
    assert.deepEqual(f.calls,reads);
    const retry=html.match(/href="([^"]+)">\s*Retry this exact timetable term<[/]a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),'https://synthetic.test');
    assert.equal(target.pathname,'/workspace/'+school+'/timetable');
    assert.deepEqual(Object.fromEntries(target.searchParams),query);
    verified=true;f.calls.length=0;
    const complete=await f.render(school,Object.fromEntries(target.searchParams));
    assert.match(complete,/Mathematics/);
    assert.match(complete,/Autumn term/);
    assert.doesNotMatch(complete,/Retry this exact timetable term|Conflicting shorter term/);
    if(view)assert.match(complete,/Print this class timetable/);
    else if(mode==='manage')assert.match(complete,/Synthetic period editor/);
    else assert.doesNotMatch(complete,/Synthetic period editor/);
    assert.deepEqual(f.calls,[...reads,periods,...(mode==='manage'?[subjects]:[])]);
  }
});
