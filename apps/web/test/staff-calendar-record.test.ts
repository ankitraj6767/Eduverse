import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import React from 'react';
import ts from 'typescript';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),eventId:id(2)},token='synthetic-calendar-staff',headers={'Cache-Control':'no-store'};
const school={id:scope.schoolId,displayName:'Synthetic school',permissions:['calendar.read']};
const record={id:scope.eventId,yearId:id(3),classId:id(4),yearLabel:'Synthetic year',classLabel:'Synthetic class',section:'A',
 title:'Synthetic exact event',kind:'EVENT',startsOn:'2026-03-01',endsOn:'2026-03-02',state:'DRAFT',revision:0};
const path='/api/v1/schools/'+scope.schoolId+'/calendar-events/'+scope.eventId;
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports);return mod.exports as T;
}
type Options={member?:(n:number)=>typeof school[];reply?:()=>Response;current?:()=>string};
function fixture(o:Options={}){
 const trace:string[]=[];let m=0;
 const auth={sessionToken:async()=>o.current?.()??token};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++m)??[school];},
 response:async(p:string,t:string,b?:unknown,method='GET')=>{
  assert.equal(t,token);assert.equal(p,path);assert.equal(method,'GET');assert.equal(b,undefined);trace.push(p);
  const value=o.reply?.()??Response.json(record,{headers});if(!value.ok)throw new ApiError(value.status);return value;
 }};
 const contracts=load<typeof import('../lib/calendar-event-contracts')>('../lib/calendar-event-contracts.ts',{});
 const helper=load<typeof import('../lib/staff-calendar-record')>('../lib/staff-calendar-record.ts',{'server-only':{},'./api':api,'./auth':auth,'./calendar-event-contracts':contracts});
 const frame={HomeworkFrame:({children,beforeMain}:{children:React.ReactNode;beforeMain?:React.ReactNode})=>React.createElement('main',null,beforeMain,children)};
 const page=load<typeof import('../app/workspace/[schoolId]/calendar-events/[eventId]/record/page')>('../app/workspace/[schoolId]/calendar-events/[eventId]/record/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},'../../../../../../lib/api':api,
  '../../../../../../lib/auth':auth,'../../../../../../lib/staff-calendar-record':helper,'../../../../../../lib/calendar-event-contracts':contracts,
  '../../../homework/frame':frame,'../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'}});
 return {trace,render:async(q:Record<string,string|string[]|undefined>={},s=scope)=>renderToStaticMarkup(await page.default({params:Promise.resolve(s),searchParams:Promise.resolve(q)})),contracts,frame};
}
test('known private draft, published or cancelled record exact point only, manager OR reader, no write or delivery claim',async()=>{
 for(const permissions of [['calendar.read'],['calendar.manage']]){
  for(const [state,revision,caption] of [['DRAFT',0,'Draft'],['PUBLISHED',1,'Published'],['CANCELLED',2,'Cancelled']] as const){
   const f=fixture({member:()=>[{...school,permissions}],reply:()=>Response.json({...record,state,revision},{headers})}),html=await f.render();
   assert.match(html,/retained guard fixture/);assert.match(html,/Synthetic exact event/);
   assert.match(html,new RegExp(caption+' · Recorded revision '+revision));assert.match(html,/Class-specific: Synthetic class/);
   assert.match(html,/does not establish family access, registration, actual closure effect, attendance or notification delivery/);
   assert.doesNotMatch(html,/<form|<button/);assert.deepEqual(f.trace,['membership',path,'membership']);
  }
 }
 const closure=fixture({reply:()=>Response.json({...record,kind:'CLOSURE',classId:null,classLabel:null,section:null},{headers})});
 assert.match(await closure.render(),/School-wide/);
 const query=fixture();await assert.rejects(query.render({from:'2026-03-01'}),/not found/);assert.equal(query.trace.length,0);
});
test('private exact record refuses malformed scope, role, peer id, and late grant or bearer loss; no fallback',async()=>{
 for(const rows of [[school,school],[school,{...school,id:id(9).toUpperCase()}],[{...school,permissions:[]}],[]]){
  const f=fixture({member:()=>rows});await assert.rejects(f.render(),/not found/);assert.deepEqual(f.trace,['membership']);
 }
 const wrong=fixture({reply:()=>Response.json({...record,id:id(9)},{headers})});
 assert.match(await wrong.render(),/No record details are shown/);assert.deepEqual(wrong.trace,['membership',path,'membership']);
 const missing=fixture({reply:()=>new Response(null,{status:404,headers})});await assert.rejects(missing.render(),/not found/);
 const denied=fixture({reply:()=>new Response(null,{status:403,headers})});await assert.rejects(denied.render(),/not found/);
 const late=fixture({member:n=>n===1?[school]:[{...school,permissions:[]}]});await assert.rejects(late.render(),/not found/);
 let active=token;const switched=fixture({current:()=>active,reply:()=>{active='rotated';return Response.json(record,{headers});}});
 await assert.rejects(switched.render(),/not found/);assert.deepEqual(switched.trace,['membership',path]);
 const malformed=fixture();await assert.rejects(malformed.render({}, {...scope,eventId:id(2).toUpperCase()}),/not found/);assert.equal(malformed.trace.length,0);
});
test('private exact point strict native closed shape, duplicate and numeric lexemes, cache/age/partial/length bounds',async()=>{
 for(const reply of [
  ()=>Response.json({...record,family:'never expose'},{headers}),
  ()=>Response.json({...record,classId:null},{headers}),
  ()=>Response.json({...record,startsOn:'2026-04-01'},{headers}),
  ()=>Response.json(record),()=>Response.json(record,{headers:{...headers,Age:'1'}}),
  ()=>Response.json(record,{headers:{...headers,'Cache-Control':'no-store, public'}}),()=>Response.json(record,{status:206,headers}),
  ()=>Response.json(record,{headers:{...headers,'Content-Length':'1'}}),
  ()=>new Response(JSON.stringify(record).replace('"revision":0','"revision":0e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(record).replace('"revision":0','"revision":0,"revision":0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify({...record,title:'x'.repeat(9000)}),{headers:{...headers,'Content-Type':'application/json'}}),
 ]){
  const f=fixture({reply}),html=await f.render();assert.match(html,/No record details are shown/);
  assert.doesNotMatch(html,/Synthetic exact event|Synthetic class|never expose/);assert.deepEqual(f.trace,['membership',path,'membership']);
 }
});
test('existing date list adds only plain explicit known-record navigation, preserving existing publication check and no point traffic',async()=>{
 const f=fixture();let listCalls=0;
 const Link=({href,children}:{href:string;children:React.ReactNode})=>React.createElement('a',{href},children);
 const list=load<typeof import('../app/workspace/[schoolId]/calendar-events/page')>('../app/workspace/[schoolId]/calendar-events/page.tsx',{
  'next/link':Link,'next/navigation':{notFound:()=>{throw Error('not found');}},
  '../../../../lib/academic-view':{signedSchool:async()=>({school,token}),academicView:(promise:Promise<unknown>)=>promise},
  '../../../../lib/event-capacity-api':{getEventCapacityCapability:()=>{throw Error('Unexpected capacity');}},
  '../../../../lib/event-capacity-contracts':{EVENT_CAPACITY_GRANTS:['calendar.registrations.manage']},
  '../../../../lib/api':{ApiError},'../../../../lib/auth':{sessionToken:async()=>token},
  '../../../../lib/reviewed-calendar-replacement-api':{calendarReplacementEnabled:()=>false},
  '../../../../lib/calendar-event-api':{calendarEvents:async()=>{listCalls++;return [{...record,state:'PUBLISHED',revision:1}];}},
  '../../../../lib/calendar-event-contracts':f.contracts,'../../../../lib/staff-calendar-month':{staffCalendarMonth:()=>null},
  '../homework/frame':f.frame,'./calendar.module.css':{},'./state-form':{CalendarStateForm:()=>null},
 });
 const html=renderToStaticMarkup(await list.default({params:Promise.resolve({schoolId:scope.schoolId}),searchParams:Promise.resolve({from:record.startsOn,to:record.endsOn})}));
 assert.match(html,new RegExp('/calendar-events/'+scope.eventId+'/record"[^>]*>Check saved record for Synthetic exact event'));
 assert.match(html,/Check publication for Synthetic exact event/);
 assert.equal(listCalls,1);assert.equal(f.trace.length,0);
});
