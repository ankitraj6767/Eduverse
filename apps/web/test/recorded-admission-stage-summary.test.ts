import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {stageSummaryScope,stageSummaryResult,stageSummaryApiPath} from '../lib/recorded-admission-stage-summary-contracts.ts';

const id=(n:number)=>'a1540000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),pipelineId:id(2)};
const rows=[{stageKey:'waiting',stageLabel:'Waiting for review',outcome:'OPEN',recordedCaseCount:2},
 {stageKey:'accepted',stageLabel:'Accepted',outcome:'ADMITTED',recordedCaseCount:0}];
const answer={...scope,recordedCaseCount:2,stages:rows};
const path=stageSummaryApiPath(scope),members='/api/v1/me/schools';
const headers={'Cache-Control':'no-store'},token='synthetic-stage-summary-reader',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['admissions.read']};
type Options={member?:(n:number)=>Response;reply?:()=>Response;current?:()=>string};
function fixture(opts:Options={}){
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
  assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
  assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
  const p=input.pathname+input.search;calls.push(p);
  if(p===members)return opts.member?.(++membershipCalls)??Response.json([member]);
  assert.equal(p,path);return opts.reply?.()??Response.json(answer,{headers});
 };
 function load(file:string):Record<string,unknown>{
  if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?.()??token};
  const cached=modules.get(file);if(cached)return cached;
  const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
   jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
  compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
   if(name==='server-only')return {};
   if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
   if(name==='next/link')return ({children,...attrs}:{children?:ReactNode;href:string})=>createElement('a',attrs,children);
   if(!name.startsWith('.'))return external(name);
   const local=resolve(dirname(file),name);
   for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
   throw Error('Unexpected dependency '+name);
  },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
  return mod.exports;
 }
 async function render(query:Record<string,string|string[]|undefined>={},route=scope){
  const page=load(resolve(web,'app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/stage-summary/page.tsx')).default as
   (p:{params:Promise<typeof scope>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
  return renderToStaticMarkup(await page({params:Promise.resolve(route),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}

test('closed exact scope, configured unique stages and complete count partition',()=>{
 assert.equal(stageSummaryScope.safeParse(scope).success,true);
 assert.equal(stageSummaryScope.safeParse({...scope,pipelineId:'../other'}).success,false);
 assert.equal(stageSummaryResult.safeParse(answer).success,true);
 for(const bad of [{...answer,recordedCaseCount:3},{...answer,stages:[rows[0],rows[0]]},
  {...answer,stages:[rows[0]]},{...answer,stages:[rows[0],{...rows[1],stageLabel:''}]},
  {...answer,stages:[rows[0],{...rows[1],outcome:'ENROLLED'}]},
  {...answer,stages:[rows[0],{...rows[1],stageKey:'accepted\n'}]},{...answer,stages:[rows[0],{...rows[1],caseId:id(8)}]}])
  assert.equal(stageSummaryResult.safeParse(bad).success,false);
});
test('current exact pipeline report renders stage zero only for configured stage and no case identity or mutation',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/Total of complete recorded case counts: <strong>2<\/strong>/);
 assert.match(html,/<th scope="row">Accepted<\/th><td>Admitted case<\/td><td>0<\/td>/);
 assert.match(html,/does not establish that the applicant has been enrolled/);
 assert.match(html,/not unique applicants, historical stage movement, a conversion rate or a funnel/);
 assert.match(html,/id="checking-current-report-access"/);
 assert.doesNotMatch(html,/name="applicantName"|<form/);
 assert.deepEqual(f.calls,[members,path,members]);
 const empty=fixture({reply:()=>Response.json({...answer,recordedCaseCount:0,stages:rows.map(s=>({...s,recordedCaseCount:0}))},{headers})});
 assert.match(await empty.render(),/Total of complete recorded case counts: <strong>0<\/strong>/);
 const denied=fixture({member:()=>Response.json([{...member,permissions:['admissions.configure','admissions.intake','admissions.transition']}])});
 await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members]);
 const query=fixture();await assert.rejects(()=>query.render({from:'2001-01-01'}),/not found/);assert.deepEqual(query.calls,[]);
});
test('partial, substituted, malformed or nonprivate bytes display no counts or implied zero',async()=>{
 for(const reply of [
  ()=>Response.json({...answer,schoolId:id(9)},{headers}),
  ()=>Response.json({...answer,pipelineId:id(8)},{headers}),
  ()=>Response.json({...answer,recordedCaseCount:3},{headers}),
  ()=>Response.json({...answer,stages:[rows[0],{...rows[1],applicantName:'Private'}]},{headers}),
  ()=>Response.json({...answer,stages:[]},{headers}),
  ()=>Response.json(answer),()=>Response.json(answer,{status:206,headers}),
  ()=>new Response(JSON.stringify(answer).replace('"recordedCaseCount":2','"recordedCaseCount":2e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer).replace('"recordedCaseCount":2','"recordedCaseCount":1,"recordedCaseCount":2'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
  ()=>Response.json(answer,{headers:{'Cache-Control':'public, no-store'}}),()=>new Response(null,{status:409}),
 ]){
  const f=fixture({reply});const html=await f.render();
  assert.doesNotMatch(html,/Total of complete recorded case counts|Waiting for review|Zero means/);assert.match(html,/No totals or partial results are shown/);
  assert.deepEqual(f.calls,[members,path,members]);
 }
 for(const status of [403,404])await assert.rejects(()=>fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
 let current=token;const swap=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swap.render(),/not found/);assert.deepEqual(swap.calls,[members,path]);
 const lost=fixture({member:n=>Response.json(n===1?[member]:[])});await assert.rejects(()=>lost.render(),/not found/);assert.deepEqual(lost.calls,[members,path,members]);
 const dup=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 const alias=fixture({member:()=>Response.json([member,{...member,id:id(8)},{...member,id:id(8).toUpperCase()}])});
 await assert.rejects(()=>alias.render(),/not found/);assert.deepEqual(alias.calls,[members]);
});
test('legacy pipeline link is exact read-only authority and never prefetches the report',()=>{
 const source=readFileSync(resolve(web,'app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/page.tsx'),'utf8');
 assert.ok(source.includes("school.permissions.includes('admissions.read')&&<p><a"));
 assert.ok(source.includes("href={url+'/pipelines/'+workflow.id+'/stage-summary'}"));
});
