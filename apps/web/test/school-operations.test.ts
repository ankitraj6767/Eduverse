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

test('the actual operations dashboard distinguishes learner placements in current academic years from events on the selected day',async()=>{
  const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
  const origin='http://127.0.0.1:8080',token='synthetic-operations-reader';
  const overview='/api/v1/schools/'+school+'/operations/overview',members='/api/v1/me/schools';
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
      permissions:['analytics.overview.read','students.read','academics.read']}]);
    assert.equal(url.pathname,overview);
    return Response.json({...result,learners:{rostered:5,placedToday:3},attendanceDay:url.searchParams.get('day')??result.schoolToday});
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
      if(name==='next/navigation')return {notFound:()=>assert.fail('Known authorized overview was denied')};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./download')return {OperationsCsvDownload:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/operations/page.tsx')) as typeof import('../app/workspace/[schoolId]/operations/page.tsx');
  const params=Promise.resolve({schoolId:school});
  for(const day of [undefined,result.attendanceDay]){
    const html=renderToStaticMarkup(await route.default({params,searchParams:Promise.resolve(day?{day}:{})}));
    assert.doesNotMatch(html,/<dt>Placed today<\/dt>/);
    assert.match(html,/<dt>Learners placed in a current academic year<\/dt><dd>3<\/dd>/);
    assert.match(html,/The date filter changes attendance only/);
  }
  assert.deepEqual(calls,[members,overview,members,overview+'?day='+result.attendanceDay]);
});
