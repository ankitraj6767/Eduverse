import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/admission-document-content-contracts.ts';
import * as common from '../lib/contracts.ts';

const external = createRequire(import.meta.url);
const id = (number: number) => 'e8fa2a52-cbb5-4f76-96d2-' + String(number).padStart(12,'0');
const school = id(1), caseId = id(2), caseListAfter = id(3);
const caseUrl = '/workspace/'+school+'/admissions/'+caseId;
const native = '/api/v1/schools/'+school+'/admission-cases/'+caseId+'/documents';
const ctx = {caseListAfter,revisionAfter:'4'};
const denial = new Error('Synthetic role or exact case denied');
const row = (n: number, state = 'PENDING') => ({id:id(n),label:'Synthetic slot '+n,state});
class ApiError extends Error {
  readonly status: number;
  constructor(status: number){super('Synthetic native failure');this.status=status;}
}
function load<T>(path:string, dependencies:Record<string,unknown>):T {
  const target=new URL(path,import.meta.url);
  const output=ts.transpileModule(readFileSync(target,'utf8'),{fileName:target.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const symbols={};
  compileFunction(output,['require','exports'])((name:string)=>Object.hasOwn(dependencies,name)?dependencies[name]:external(name),symbols);
  return symbols as T;
}
function fixture(reply:()=>Response, canManage = true, admitted = true){
  const trace:string[]=[];
  const api={ApiError, async response(path:string,token:string, ...rest:unknown[]){
    assert.equal(token,'ordinary-synthetic-staff');
    assert.deepEqual(rest,[]);
    trace.push(path);
    return reply();
  }};
  const lib=load<typeof import('../lib/admission-document-register.ts')>('../lib/admission-document-register.ts',{
    'server-only':{},'./api':api,'./contracts':common,'./admission-document-content-contracts':contracts,
  });
  const route=load<typeof import('../app/workspace/[schoolId]/admissions/[caseId]/documents/page')>(
    '../app/workspace/[schoolId]/admissions/[caseId]/documents/page.tsx',{
    'next/navigation':{notFound(){throw denial;}},
    '../../../../../../lib/api':api,'../../../../../../lib/contracts':common,
    '../../../../../../lib/admission-document-register':lib,
    '../../../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
    '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    '../../access':{
      async schoolForAdmissions(requested:string){
        if(!admitted||requested!==school)throw denial;
        return {school:{id:school,displayName:'Synthetic school',permissions:canManage?['admissions.documents.manage']:[]},token:'ordinary-synthetic-staff'};
      },
      onAdmissionError(error:unknown):never{throw error;},
    },
  }).default;
  return {trace,lib,render:async (searchParams:Record<string,string|string[]|undefined>=ctx)=>{
    const view=await route({params:Promise.resolve({schoolId:school,caseId}),searchParams:Promise.resolve(searchParams)});
    return renderToStaticMarkup(view);
  }};
}
function href(html:string,label:string){
  const anchor=[...html.matchAll(/<a\b([^>]*)>([^<]*)<\/a>/g)].find(row=>row[2]===label);
  const raw=anchor?.[1].match(/\bhref="([^"]+)"/)?.[1];
  assert.ok(raw,'Missing exact action '+label);
  return new URL(raw.replaceAll('&amp;','&'),'https://synthetic.test');
}
test('staff document register shows only a bounded exact-case upload and scan page, not bytes, approval or review',async()=>{
  const rows=Array.from({length:17},(_,n)=>({...row(10+n,['PENDING','SCANNING','CLEAN','QUARANTINED'][n%4]),
    objectKey:'private-fixture-object',digest:'private-fixture-digest',reviewer:'private-fixture-human'}));
  const f=fixture(()=>Response.json(rows));
  const body=await f.render();
  for(const text of ['Synthetic slot 10','Pending upload','Awaiting scan result','Scan reports clean','Quarantined',
    'A clean scan does not mean an officer reviewed']) assert.ok(body.includes(text));
  assert.ok(!/Synthetic slot 26|private-fixture-|aria-label="Upload|download|<form/i.test(body));
  const next=href(body,'Next page');
  assert.equal(next.pathname,caseUrl+'/documents');
  assert.deepEqual(Object.fromEntries(next.searchParams),{...ctx,after:id(25)});
  const back=href(body,'Back to this admission case');
  assert.equal(back.pathname,caseUrl);
  assert.deepEqual(Object.fromEntries(back.searchParams),ctx);
  assert.deepEqual(f.trace,[native+'?limit=17']);
});
test('authorized same document page can be retried without treating an unverified result as empty or rendering a partial list',async()=>{
  const cursor=id(13);
  const replies=[
    ()=>Response.json([row(14)],{status:202}),
    ()=>Response.json([row(14)],{status:206}),
    ()=>Response.json([row(14)],{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>Response.json([row(15),row(14)]),
    ()=>Response.json([row(14),row(14)]),
    ()=>Response.json([row(13)]),
    ()=>Response.json([row(14,'UNOBSERVED')]),
    ()=>{throw new ApiError(503);},
  ];
  for(const reply of replies){
    const f=fixture(reply);
    const body=await f.render({...ctx,after:cursor});
    assert.match(body,/The current page could not be verified/);
    assert.doesNotMatch(body,/Synthetic slot|Next page|First page|No document slots/);
    const exact=href(body,'Check this document page again');
    assert.equal(exact.pathname,caseUrl+'/documents');
    assert.deepEqual(Object.fromEntries(exact.searchParams),{...ctx,after:cursor});
    assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor]);
  }
  const empty=fixture(()=>Response.json([]));
  const body=await empty.render({...ctx,after:cursor});
  assert.match(body,/No document slots were returned on this page/);
  assert.deepEqual(Object.fromEntries(href(body,'First page').searchParams),ctx);
});
test('document register never calls native listings without both staff gates or with an ambiguous selection',async()=>{
  for(const f of [fixture(()=>Response.json([row(14)]),false),fixture(()=>Response.json([row(14)]),true,false)]){
    await assert.rejects(f.render(),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const params of [{revisionAfter:'00'},{caseListAfter:[id(1),id(2)]},{after:'bad'},{invalid:'value'}]){
    const f=fixture(()=>Response.json([row(14)]));
    await assert.rejects(f.render(params),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const status of [401,403,404,429]){
    const f=fixture(()=>{throw new ApiError(status);});
    await assert.rejects(f.render(),ApiError);
    assert.deepEqual(f.trace,[native+'?limit=17']);
  }
});
