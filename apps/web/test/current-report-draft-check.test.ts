import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import {renderToStaticMarkup} from 'react-dom/server';
import React from 'react';
import ts from 'typescript';
const ext=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const x={schoolId:id(1),yearId:id(2),termId:id(3),studentId:id(4)},token='synthetic-report-author';
const school={id:x.schoolId,displayName:'Synthetic school',permissions:['reports.cards.draft']};
const headers={'Cache-Control':'no-store','X-Eduverse-Report-Draft-Scope':'current-v1'};
const context={classId:id(5),classLabel:'Never render class',section:'A',studentName:'Never render learner',termLabel:'Never render term',startsOn:'2026-01-01',endsOn:'2026-06-30'};
const draft={id:id(6),templateId:id(7),cardRevision:2,version:2,content:{
 studentName:context.studentName,classLabel:context.classLabel,section:context.section,termLabel:context.termLabel,templateLabel:'Never render template',
 sections:[{kind:'EXAM_RESULTS',heading:'Never render heading'},{kind:'TEACHER_REMARKS',heading:'Never render remarks'}],
 exams:[{examId:id(8),markVersion:1,examTitle:'Never render exam',subjectLabel:'Never render subject',status:'SCORED',points:4.25,maximumPoints:5,gradeLabel:null}],
 attendance:[],teacherRemarks:'Never render private remarks',principalRemarks:null}};
const path='/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId+'/terms/'+x.termId+'/students/'+x.studentId+'/report-card';
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>,fetcher?:typeof fetch):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:ext(n),mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});return mod.exports as T;
}
type Options={member?:(n:number)=>typeof school[];context?:(n:number)=>Response;reply?:()=>Response;current?:()=>string};
function fixture(o:Options={}){
 const trace:string[]=[];let m=0,c=0;
 const auth={sessionToken:async()=>o.current?.()??token};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++m)??[school];}};
 const fetcher:typeof fetch=async(url,opts)=>{
  assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');assert.equal(url.search,'');assert.equal(opts?.method,'GET');
  assert.equal(opts?.body,undefined);assert.equal(opts?.cache,'no-store');assert.equal(opts?.redirect,'error');
  assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+token);trace.push(url.pathname);
  if(url.pathname===path+'/context')return o.context?.(++c)??Response.json(context,{headers});
  assert.equal(url.pathname,path);return o.reply?.()??Response.json(draft,{headers});
 };
 const templates=load<typeof import('../lib/report-template-contracts')>('../lib/report-template-contracts.ts',{});
 const contracts=load<typeof import('../lib/report-card-draft-contracts')>('../lib/report-card-draft-contracts.ts',{'./report-template-contracts.ts':templates});
 const helper=load<typeof import('../lib/current-report-draft-check')>('../lib/current-report-draft-check.ts',{'server-only':{},'./api':api,'./auth':auth,'./report-card-draft-contracts':contracts},fetcher);
 const prefix='../../../../../../../../lib/';
 const page=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/current-check/page')>(
  '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/current-check/page.tsx',{
   'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
   [prefix+'api']:api,[prefix+'auth']:auth,[prefix+'current-report-draft-check']:helper,[prefix+'report-card-draft-contracts']:contracts,
   '../../../../../homework/frame':{HomeworkFrame:({children,beforeMain}:{children:React.ReactNode;beforeMain?:React.ReactNode})=>React.createElement('main',null,beforeMain,children)},
   '../../../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},
 });
 return {trace,render:async(query:Record<string,string|string[]|undefined>={},scope=x)=>renderToStaticMarkup(await page.default({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}))};
}
test('marked exact current version or empty authorized marked absence only; no private report content',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/retained guard fixture/);assert.match(html,/Private draft version 2 was recorded as current/);
 assert.doesNotMatch(html,/Never render|<form|<button/);
 assert.deepEqual(f.trace,['membership',path+'/context',path,'membership',path+'/context','membership','membership']);
 const empty=fixture({reply:()=>new Response(null,{status:404,headers})});
 const none=await empty.render();assert.match(none,/No report card was recorded in this exact currently authorized/);assert.doesNotMatch(none,/Never render/);
 assert.deepEqual(empty.trace,f.trace);
 const unmarked=fixture({reply:()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store'}})});
 assert.match(await unmarked.render(),/does not mean no report card exists/);
});
test('unmarked, malformed or stale private point and context fail closed, never absence or current version',async()=>{
 for(const reply of [
  ()=>Response.json(draft),()=>Response.json(draft,{headers:{...headers,'X-Eduverse-Report-Draft-Scope':'current-v1, current-v1'}}),
  ()=>new Response('not empty',{status:404,headers}),()=>new Response(null,{status:404,headers:{...headers,Age:'1'}}),
  ()=>Response.json({...draft,version:1},{headers}),()=>Response.json({...draft,extra:'Never render unexpected'},{headers}),
  ()=>Response.json({...draft,content:{...draft.content,extra:'Never render unexpected'}},{headers}),
  ()=>Response.json(draft,{status:206,headers}),
  ()=>new Response(JSON.stringify(draft).replace('"version":2','"version":2e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(draft).replace('"version":2','"version":2,"version":2'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>Response.json(draft,{headers:{...headers,'Cache-Control':'no-store, public'}}),
 ]){
  const f=fixture({reply}),html=await f.render();assert.match(html,/does not mean no report card exists/);
  assert.doesNotMatch(html,/No report card was recorded|Private draft version 2|Never render/);
 }
 const before=fixture({context:()=>Response.json(context,{headers:{'Cache-Control':'no-store'}})});
 assert.match(await before.render(),/does not mean no report card exists/);assert.ok(!before.trace.includes(path));
 const late=fixture({context:n=>Response.json(n===1?context:{...context,classId:id(9)},{headers})});
 assert.match(await late.render(),/does not mean no report card exists/);
});
test('current scope, duplicate/noncanonical member, revocation or session switch deny; no query fallback',async()=>{
 for(const member of [()=>[school,school],()=>[school,{...school,id:id(9).toUpperCase()}],()=>[{...school,permissions:['reports.cards.approve']}],
  (n:number)=>n===1?[school]:[{...school,permissions:[]}]]){
  const f=fixture({member});await assert.rejects(f.render(),/not found/);
 }
 const denied=fixture({reply:()=>new Response(null,{status:403,headers})});await assert.rejects(denied.render(),/not found/);
 const query=fixture();await assert.rejects(query.render({version:'1'}),/not found/);assert.equal(query.trace.length,0);
 let active=token;const changed=fixture({current:()=>active,reply:()=>{active='rotated';return Response.json(draft,{headers});}});
 await assert.rejects(changed.render(),/not found/);assert.deepEqual(changed.trace,['membership',path+'/context',path]);
});
