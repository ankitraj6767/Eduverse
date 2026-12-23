import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3),termId:id(4)},token='synthetic-teacher',headers={'Cache-Control':'no-store'};
const school={id:scope.schoolId,displayName:'Synthetic school',permissions:[] as string[]};
const assignment={yearId:scope.yearId,classId:scope.classId,yearLabel:'Synthetic year',label:'Synthetic class',section:'A',startsOn:'2026-01-01',endsOn:'2026-12-31',attendanceAvailable:false,canMarkAttendance:false};
const result={...scope,on:'2026-03-03',termStartsOn:'2026-01-01',termEndsOn:'2026-06-30',regularPeriods:[{
 id:id(5),subjectCode:'TEST',subjectLabel:'Synthetic lesson',weekday:2,startsAt:'10:00',endsAt:'11:00'}]};
const path='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+'/terms/'+scope.termId+'/my-regular-timetable/day/today';
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports);return mod.exports as T;
}
type Options={member?:(n:number)=>typeof school[];assigned?:(n:number)=>typeof assignment[];reply?:()=>Response;current?:()=>string};
function fixture(o:Options={}){
 const trace:string[]=[];let m=0,a=0;
 const secret=new Uint8Array(32).fill(9);
 const auth={sessionToken:async()=>o.current?.()??token,key:()=>secret};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++m)??[school];},
 response:async(p:string,t:string,b?:unknown,method='GET')=>{
  assert.equal(t,token);assert.equal(p,path);assert.equal(method,'GET');assert.equal(b,undefined);trace.push(p);
  const value=o.reply?.()??Response.json(result,{headers});if(!value.ok)throw new ApiError(value.status);return value;
 }};
 const assignments={assignedClasses:async(t:string,s:string,opts:unknown)=>{assert.equal(t,token);assert.equal(s,scope.schoolId);assert.deepEqual(opts,{requireCompleteResponse:true});
  trace.push('assignment');return o.assigned?.(++a)??[assignment];}};
 const contracts=load<typeof import('../lib/own-teacher-day-contracts')>('../lib/own-teacher-day-contracts.ts',{});
 const dated=load<typeof import('../lib/own-teacher-day-api')>('../lib/own-teacher-day-api.ts',{'server-only':{},'./api':api,'./auth':auth,'./assigned-class-api':assignments,'./own-teacher-day-contracts':contracts});
 const helper=load<typeof import('../lib/own-teacher-today-api')>('../lib/own-teacher-today-api.ts',{
  'server-only':{},'./api':api,'./auth':auth,'./assigned-class-api':assignments,'./own-teacher-day-api':dated,'./own-teacher-day-contracts':contracts});
 const lessonContracts=load<typeof import('../lib/dated-lesson-plan-contracts')>('../lib/dated-lesson-plan-contracts.ts',{});
 const lessonTicket=load<typeof import('../lib/original-lesson-ticket')>('../lib/original-lesson-ticket.ts',{'./dated-lesson-plan-contracts.ts':lessonContracts});
 const lessonApi=load<typeof import('../lib/original-lesson-api')>('../lib/original-lesson-api.ts',{'server-only':{},'./api':api,'./auth':auth,'./assigned-class-api':assignments,'./dated-lesson-plan-contracts':lessonContracts,'./original-lesson-ticket':lessonTicket});
 const page=load<typeof import('../app/workspace/[schoolId]/my-regular-timetable/day/[yearId]/[classId]/[termId]/today/page')>(
 '../app/workspace/[schoolId]/my-regular-timetable/day/[yearId]/[classId]/[termId]/today/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
  '../../../../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},
  '../../../../../../../../../lib/api':api,'../../../../../../../../../lib/auth':auth,
  '../../../../../../../../../lib/own-teacher-today-api':helper,'../../../../../../../../../lib/own-teacher-day-contracts':contracts,
  '../../../../../../../../../lib/dated-lesson-plan-contracts':lessonContracts,'../../../../../../../../../lib/original-lesson-api':lessonApi,
  '../../../../../../../../../lib/original-lesson-ticket':lessonTicket});
 return {trace,open: (selection:string,bearer=token)=>lessonTicket.openOriginalLesson(secret,bearer,scope.schoolId,selection),render:async(q:Record<string,string|string[]|undefined>={},s=scope)=>renderToStaticMarkup(await page.default({params:Promise.resolve(s),searchParams:Promise.resolve(q)}))};
}
test('server selected school-local date only and exact assigned own period under same current bearer, empty distinct',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/retained guard fixture/);assert.match(html,/Server-selected school-local date/);assert.match(html,/2026-03-03/);
 assert.match(html,/Synthetic lesson/);assert.match(html,/10:00/);assert.match(html,/11:00/);assert.match(html,/not a complete daily or school-wide schedule/);
 assert.deepEqual(f.trace,['membership','assignment',path,'membership','assignment']);
 const empty=fixture({reply:()=>Response.json({...result,regularPeriods:[]},{headers})});
 assert.match(await empty.render(),/No own regular periods were returned/);
 const missing=fixture({reply:()=>new Response(null,{status:404})});
 const neutral=await missing.render();assert.match(neutral,/could not be verified/);assert.doesNotMatch(neutral,/No own regular periods were returned|Synthetic lesson/);
 assert.deepEqual(missing.trace,['membership','assignment',path,'membership','assignment']);
 const explicit=fixture();await assert.rejects(explicit.render({on:'2026-03-03'}),/not found/);assert.equal(explicit.trace.length,0);
});
test('invalid peer or duplicate membership/assignment, late revoke or session switch cannot render stale own result',async()=>{
 for(const rows of [[school,{...school,id:id(9).toUpperCase()}],[school,school],[]]){
  const f=fixture({member:()=>rows});await assert.rejects(f.render(),/not found/);assert.deepEqual(f.trace,['membership']);
 }
 for(const rows of [[],[assignment,{...assignment,classId:id(9).toUpperCase()}],[assignment,assignment]]){
  const f=fixture({assigned:()=>rows});await assert.rejects(f.render(),/not found/);assert.deepEqual(f.trace,['membership','assignment']);
 }
 const late=fixture({assigned:n=>n===1?[assignment]:[]});await assert.rejects(late.render(),/not found/);assert.equal(late.trace.filter(v=>v===path).length,1);
 const changed=fixture({assigned:n=>[{...assignment,endsOn:n===1?'2026-12-31':'2026-10-31'}]});
 assert.match(await changed.render(),/could not be verified/);
 let active=token;const switched=fixture({current:()=>active,reply:()=>{active='rotated';return Response.json(result,{headers});}});
 await assert.rejects(switched.render(),/not found/);assert.deepEqual(switched.trace,['membership','assignment',path]);
});
test('closed exact native DTO, date/weekday, private wire, peer class and malformed count fail closed with no fallback',async()=>{
 for(const reply of [
  ()=>Response.json({...result,classId:id(9)},{headers}),
  ()=>Response.json({...result,on:'2026-03-04'},{headers}),
  ()=>Response.json({...result,termStartsOn:'2025-12-31'},{headers}),
  ()=>Response.json({...result,timezone:'invented'},{headers}),
  ()=>Response.json({...result,regularPeriods:[...result.regularPeriods,...result.regularPeriods]},{headers}),
  ()=>Response.json(result,{status:206,headers}),()=>Response.json(result),
  ()=>Response.json(result,{headers:{...headers,Age:'4'}}),
  ()=>new Response(JSON.stringify(result).replace('"weekday":2','"weekday":2e0'),{headers:{...headers,'Content-Type':'application/json'}}),
 ]){
  const f=fixture({reply});const html=await f.render();
  assert.match(html,/could not be verified/);assert.doesNotMatch(html,/Synthetic lesson|No own regular periods were returned/);
  assert.equal(f.trace.filter(v=>v===path).length,1);
 }
});

test('explicit school Today original lesson link is sealed to the exact current own period and server date only under original grant',async()=>{
 const author={...school,permissions:['lesson_plans.assigned']};
 const f=fixture({member:()=>[author]}),html=await f.render();
 assert.match(html,/Plan this original assigned lesson for school today/);
 const href=html.match(/href="([^"]+)"[^>]*>Plan this original assigned lesson for school today</)?.[1];
 assert.ok(href);
 const url=new URL(href.replaceAll('&amp;','&'),'https://synthetic.invalid');
 assert.equal(url.pathname,'/workspace/'+scope.schoolId+'/my-regular-timetable/lesson-plan');
 assert.deepEqual([...url.searchParams.keys()],['selection','date']);
 assert.equal(url.searchParams.get('date'),result.on);
 const selection=url.searchParams.get('selection');
 assert.ok(selection);
 assert.deepEqual(await f.open(selection),{kind:'period',period:{school:scope.schoolId,year:scope.yearId,cls:scope.classId,term:scope.termId,
  period:result.regularPeriods[0].id,startsOn:result.termStartsOn,endsOn:result.termEndsOn,weekday:2}});
 assert.equal(await f.open(selection,'rotated synthetic bearer'),null);
 assert.ok(!html.includes(result.regularPeriods[0].id));
 // Rendering never starts the lesson context, plan or a write.
 assert.deepEqual(f.trace,['membership','assignment',path,'membership','assignment','membership','assignment','membership','assignment']);
 const broad=fixture({member:()=>[{...school,permissions:['academics.read','lesson_plans.read','lesson_plans.draft']}]});
 assert.doesNotMatch(await broad.render(),/Plan this original assigned lesson for school today/);
 assert.deepEqual(broad.trace,['membership','assignment',path,'membership','assignment']);
});
test('late author grant loss hides link but keeps authorized recurrence; assignment or bearer loss conceals result',async()=>{
 const author={...school,permissions:['lesson_plans.assigned']};
 for(const lossAt of [3,4]){
  const f=fixture({member:n=>[n<lossAt?author:school]}),html=await f.render();
  assert.match(html,/Synthetic lesson/);assert.doesNotMatch(html,/Plan this original assigned lesson for school today/);
  assert.equal(f.trace.filter(v=>v===path).length,1);
 }
 const lost=fixture({member:()=>[author],assigned:n=>n<4?[assignment]:[]});
 await assert.rejects(lost.render(),/not found/);
 const changed=fixture({member:()=>[author],assigned:n=>[{...assignment,endsOn:n<4?assignment.endsOn:'2026-10-31'}]});
 const neutral=await changed.render();
 assert.match(neutral,/could not be verified/);assert.doesNotMatch(neutral,/Synthetic lesson|Plan this original assigned lesson for school today/);
 let active=token;
 const switched=fixture({member:()=>[author],assigned:n=>{if(n===3)active='rotated';return [assignment];},current:()=>active});
 await assert.rejects(switched.render(),/not found/);
});
