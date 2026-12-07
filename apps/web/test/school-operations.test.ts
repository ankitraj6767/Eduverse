import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {test} from 'node:test';
import {minusOperationsDays,operationsCapability,operationsOverview,operationsPath,operationsQuery,schoolOperationsCards}
  from '../lib/school-operations-contracts.ts';

const school='a39fbe8c-91ed-4e0b-9b86-82cbe511bf72';
const result={schoolToday:'2026-11-28',earliestAttendanceDay:'2026-10-29',attendanceDay:'2026-11-27',timezone:'Asia/Kolkata',
  learners:null,attendance:{marked:0,present:0,late:0,absent:0,excused:0},admissions:{cases:3},libraryInventory:null,
  circulation:null,transport:null,hostel:null};
test('only validated ISO days within server school-local window can be shown',()=>{
  assert.equal(minusOperationsDays('2024-03-01',30),'2024-01-31');
  assert.equal(operationsPath(school,'2024-02-29'),'/workspace/'+school+'/operations?day=2024-02-29');
  assert(!operationsQuery.safeParse({day:'2025-02-29'}).success);
  assert(!operationsQuery.safeParse({day:['2026-11-28','2026-11-27']}).success);
  assert(operationsOverview.safeParse(result).success);
  assert(!operationsOverview.safeParse({...result,earliestAttendanceDay:'2026-10-28'}).success);
  assert(!operationsOverview.safeParse({...result,attendanceDay:'2026-11-29'}).success);
  assert(!operationsOverview.safeParse({...result,timezone:'Browser Guess'}).success);
});
test('redacted sections are omitted; legitimate zero count remains distinct',()=>{
  const parsed=operationsOverview.parse(result),cards=schoolOperationsCards(parsed);
  assert.deepEqual(cards.map(({id})=>id),['attendance','admissions']);
  assert.deepEqual(cards[0].metrics.map(({count})=>count),[0,0,0,0,0]);
  const sparse=operationsOverview.parse({...result,admissions:null,attendance:null});
  assert.deepEqual(schoolOperationsCards(sparse),[]);
});
test('aggregate contract fails closed on malformed or privacy-expanding sections',()=>{
  const window={schoolToday:result.schoolToday,earliestAttendanceDay:result.earliestAttendanceDay,timezone:result.timezone};
  assert(operationsCapability.safeParse({enabled:true,...window}).success);
  assert(!operationsCapability.safeParse({enabled:false,...window}).success);
  assert(!operationsOverview.safeParse({...result,attendance:{...result.attendance,marked:1}}).success);
  assert(!operationsOverview.safeParse({...result,admissions:{...result.admissions,caseNames:['fictional excluded record']}}).success);
  assert(!operationsOverview.safeParse({...result,admissions:{cases:-1}}).success);
  assert(!operationsOverview.safeParse({...result,circulation:{openLoans:2,overdueToday:3}}).success);
});

function operationsFixture({baseGrant=true,attendance=true,admissions=true,learners=true,rejectDay=false,deny=false}:{
  baseGrant?:boolean;attendance?:boolean;admissions?:boolean;learners?:boolean;rejectDay?:boolean;deny?:boolean;
}={}){
  const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
  const origin='http://127.0.0.1:8080',token='synthetic-operations-reader';
  const overview='/api/v1/schools/'+school+'/operations/overview',members='/api/v1/me/schools';
  const capability='/api/v1/schools/'+school+'/operations/capabilities',notAvailable=new Error('Synthetic denied');
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===members)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:baseGrant?['analytics.overview.read','students.read','academics.read']:['students.read']}]);
    if(url.pathname===capability)return Response.json({enabled:true,schoolToday:result.schoolToday,
      earliestAttendanceDay:result.earliestAttendanceDay,timezone:result.timezone});
    assert.equal(url.pathname,overview);
    const day=url.searchParams.get('day');
    if(deny)return new Response(null,{status:403});
    if(rejectDay&&day)return new Response(null,{status:400});
    return Response.json({...result,learners:learners?{rostered:5,placedToday:3}:null,attendance:attendance?result.attendance:null,
      admissions:admissions?result.admissions:null,attendanceDay:day??result.schoolToday});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw notAvailable;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./download')return {OperationsCsvDownload:({url}:{url:string})=>createElement('a',{href:url},'Download summary CSV')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/operations/page.tsx')) as typeof import('../app/workspace/[schoolId]/operations/page.tsx');
  async function render(query:Record<string,string|string[]>={}){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
  }
  return {render,calls,overview,members,capability,notAvailable};
}
test('the actual operations dashboard distinguishes learner placements in current academic years from events on the selected day',async()=>{
  const {render,calls,overview,members}=operationsFixture();
  for(const day of [undefined,result.attendanceDay]){
    const html=await render(day?{day}:{});
    assert.doesNotMatch(html,/<dt>Placed today<\/dt>/);
    assert.match(html,/<dt>Learners placed in a current academic year<\/dt><dd>3<\/dd>/);
    assert.match(html,/The date filter changes attendance only/);
  }
  assert.deepEqual(calls,[members,overview,members,overview+'?day='+result.attendanceDay]);
});

function areaLink(html:string,text:string){
  const link=[...html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)].find(([, ,label])=>label===text);
  assert.ok(link,'Missing link: '+text);
  const raw=link[1].match(/href="([^"]+)"/)?.[1];
  assert.ok(raw);
  return new URL(raw.replaceAll('&amp;','&'),'https://school.example');
}
test('bookmarkable report area shows only its authorized totals and keeps the school-local attendance date',async()=>{
  const today=operationsFixture();
  const unfiltered=await today.render();
  assert.deepEqual(Object.fromEntries(areaLink(unfiltered,'Attendance report').searchParams),{day:result.schoolToday,area:'attendance'});
  assert.deepEqual(today.calls,[today.members,today.overview]);
  const f=operationsFixture();
  const all=await f.render({day:result.attendanceDay});
  const attendance=areaLink(all,'Attendance report'),admissions=areaLink(all,'Admissions report');
  assert.equal(attendance.pathname,operationsPath(school));
  assert.deepEqual(Object.fromEntries(attendance.searchParams),{day:result.attendanceDay,area:'attendance'});
  assert.deepEqual(Object.fromEntries(admissions.searchParams),{day:result.attendanceDay,area:'admissions'});
  assert.doesNotMatch(all,/Transport report|Hostel inventory report/);
  assert.equal(areaLink(all,'Download summary CSV').searchParams.get('day'),result.attendanceDay);
  const dated=await f.render(Object.fromEntries(attendance.searchParams));
  assert.match(dated,/aria-labelledby="operations-attendance"/);
  assert.match(dated,/<dt>Total marked<\/dt><dd>0<\/dd>/);
  assert.doesNotMatch(dated,/aria-labelledby="operations-admissions"|aria-labelledby="operations-learners"|Download summary CSV/);
  assert.match(dated,/<input type="hidden" name="area" value="attendance"\/>/);
  assert.deepEqual(Object.fromEntries(areaLink(dated,'Use school today').searchParams),{area:'attendance'});
  assert.deepEqual(Object.fromEntries(areaLink(dated,'All available areas').searchParams),{day:result.attendanceDay});
  const other=await f.render(Object.fromEntries(admissions.searchParams));
  assert.match(other,/<dt>Cases<\/dt><dd>3<\/dd>/);
  assert.doesNotMatch(other,/aria-labelledby="operations-attendance"|aria-labelledby="operations-learners"|Choose attendance date|Download summary CSV/);
  assert.deepEqual(f.calls,Array.from({length:3},()=>[f.members,f.overview+'?day='+result.attendanceDay]).flat());
});
test('a stale area bookmark never treats an unavailable grant as zero or adds an export',async()=>{
  const f=operationsFixture({attendance:false,admissions:true,learners:false});
  const html=await f.render({area:'attendance',day:result.attendanceDay});
  assert.match(html,/Report area unavailable/);
  assert.match(html,/No totals are shown for this report area/);
  assert.doesNotMatch(html,/Total marked|<dd>|Attendance report|Download summary CSV/);
  assert.deepEqual(Object.fromEntries(areaLink(html,'Return to all available areas').searchParams),{day:result.attendanceDay});
  assert.deepEqual(f.calls,[f.members,f.overview+'?day='+result.attendanceDay]);
  const revoked=operationsFixture({deny:true});
  await assert.rejects(revoked.render({area:'attendance'}),error=>error===revoked.notAvailable);
  assert.deepEqual(revoked.calls,[revoked.members,revoked.overview]);
});
test('invalid focus or missing aggregate permission cannot fetch totals; date reset keeps the selected area',async()=>{
  const f=operationsFixture();
  for(const value of [['attendance','admissions'],'unknown-report']){
    await assert.rejects(f.render({area:value}),error=>error===f.notAvailable);
  }
  assert.deepEqual(f.calls,[f.members,f.members]);
  const noGrant=operationsFixture({baseGrant:false});
  await assert.rejects(noGrant.render({area:'attendance'}),error=>error===noGrant.notAvailable);
  assert.deepEqual(noGrant.calls,[noGrant.members]);
  const rejectedDay=operationsFixture({rejectDay:true});
  const invalid=await rejectedDay.render({area:'attendance',day:'2026-12-01'});
  assert.match(invalid,/No totals are shown/);
  assert.doesNotMatch(invalid,/<dd>|Download summary CSV/);
  assert.deepEqual(Object.fromEntries(areaLink(invalid,'Reset dashboard date').searchParams),{area:'attendance'});
  assert.deepEqual(rejectedDay.calls,[rejectedDay.members,rejectedDay.overview+'?day=2026-12-01',rejectedDay.capability]);
});
