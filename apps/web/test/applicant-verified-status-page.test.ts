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

const web = fileURLToPath(new URL('../',import.meta.url));
const external = createRequire(import.meta.url);
const scope = {slug:'synthetic-school',formKey:'grade-one'};
const path = '/schools/synthetic-school/apply/grade-one/status';
const api = '/api/v1/public/schools/synthetic-school/admission-forms/grade-one/my-application/verified-status';
const origin = 'http://127.0.0.1:8080', token = 'synthetic-original-applicant';
const submittedAt = '2026-11-29T11:00:00Z';
const missing = new Error('synthetic Next notFound');
type Params = {slug: string; formKey: string};

function fixture() {
  const modules = new Map<string, Record<string, unknown>>();
  const reads:string[] = [];
  let read:()=>Response = () => new Response(null,{status:404});
  let session:string|null = token;
  const fetchMock:typeof fetch = async (url,init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.pathname+url.search,api);
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
    assert.equal(init?.body,undefined);
    reads.push(url.pathname+url.search);
    return read();
  };
  function load(file:string):Record<string,unknown> {
    const prior=modules.get(file);
    if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{
        module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0',
      },
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;}};
      if(!name.startsWith('.'))return external(name);
      const to=resolve(dirname(file),name);
      if(to===resolve(web,'lib/auth'))return {sessionToken:async()=>session};
      if(to===resolve(web,'app/mark'))return {EduverseMark:()=>null};
      if(to===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([to,to+'.ts',to+'.tsx'].find(existsSync)??to);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchMock,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {default: Page}=load(resolve(web,'app/schools/[slug]/apply/[formKey]/status/page.tsx')) as {
    default:(input:{params:Promise<Params>})=>Promise<ReactNode>;
  };
  return {reads,reply:(next:()=>Response)=>{read=next;},anonymous:()=>{session=null;},
    render:(params:Params=scope)=>Page({params:Promise.resolve(params)}).then(node=>renderToStaticMarkup(createElement('div',null,node)))};
}
const accepted=(outcome:string)=>Response.json({outcome,submittedAt},{headers:{'Cache-Control':'no-store'}});

test('read-only applicant status uses one exact authorized GET and no public form, membership or receipt lookup',async()=>{
  const f=fixture();
  for(const [outcome,label] of [['OPEN','Under review'],['ADMITTED','Approved'],['REJECTED','Not approved'],['WITHDRAWN','Withdrawn']]){
    f.reply(()=>accepted(outcome));
    const markup=await f.render();
    assert.ok(markup.includes('>'+label+'</p>'));
    assert.ok(markup.toLowerCase().includes('datetime="'+submittedAt.toLowerCase()+'"'));
    assert.ok(!markup.includes('APP-'));
    assert.ok(!markup.includes('Submit application'));
    assert.ok(!markup.includes('Review application cancellation'));
    assert.ok(markup.includes('href="'+path+'">Check status again'));
    assert.equal(markup.includes('Approval does not confirm enrollment'),outcome==='ADMITTED');
    assert.deepEqual(f.reads.splice(0),[api]);
  }
});

test('no record leaks on cross-scope denial, anonymous or loss of verified sign-in',async()=>{
  const f=fixture();
  await assert.rejects(f.render({slug:'../another',formKey:'grade-one'}),missing);
  assert.deepEqual(f.reads,[]);
  await assert.rejects(f.render(),missing);
  assert.deepEqual(f.reads.splice(0),[api]);
  for(const status of [401,403]){
    f.reply(()=>new Response(null,{status}));
    const markup=await f.render();
    assert.match(markup,/Sign in with the same verified account/);
    assert.doesNotMatch(markup,/Submitted at|Under review|Approved|Withdrawn/);
    assert.deepEqual(f.reads.splice(0),[api]);
  }
  f.anonymous();
  const signedOut=await f.render();
  assert.match(signedOut,/applySchool=synthetic-school&amp;applyForm=grade-one/);
  assert.doesNotMatch(signedOut,/Submitted at|Under review|Approved|Withdrawn/);
  assert.deepEqual(f.reads,[]);
});

test('partial, cached, malformed or refused status cannot become a fresh outcome, receipt or resubmit',async()=>{
  const f=fixture();
  const privateResponse={'Cache-Control':'no-store'};
  for(const rejected of [
    ()=>Response.json({outcome:'OPEN',submittedAt},{status:202,headers:privateResponse}),
    ()=>Response.json({outcome:'OPEN',submittedAt},{headers:{...privateResponse,'Content-Range':'bytes 0-50/51'}}),
    ()=>Response.json({outcome:'OPEN',submittedAt}),
    ()=>Response.json({outcome:'ADMITTED',submittedAt},{headers:{'Cache-Control':'private="x,no-store,y"'}}),
    ()=>Response.json({outcome:'ADMITTED',submittedAt},{headers:{'Cache-Control':'private="x", no-store'}}),
    ()=>Response.json({outcome:'ADMITTED',submittedAt},{headers:{'Cache-Control':'no-store=false'}}),
    ()=>new Response(JSON.stringify({outcome:'OPEN',submittedAt}),{headers:{...privateResponse,'Content-Type':'text/html'}}),
    ()=>Response.json({outcome:'ADMITTED',submittedAt,reference:'APP-MUST-NOT-LEAK'},{headers:privateResponse}),
    ()=>Response.json({outcome:'OPEN',submittedAt:'not-a-date'},{headers:privateResponse}),
    ()=>Response.json({outcome:'ENROLLED',submittedAt},{headers:privateResponse}),
    ()=>new Response(null,{status:429}),
    ()=>new Response(null,{status:503}),
    ()=>{throw new DOMException('Synthetic read timeout','TimeoutError');},
  ]){
    f.reply(rejected);
    const markup=await f.render();
    assert.match(markup,/We couldn’t verify the current status/);
    assert.ok(markup.includes('href="'+path+'">Check status again'));
    assert.doesNotMatch(markup,/APP-MUST-NOT-LEAK|Submitted at|Under review|Approved|Withdrawn|Submit application/);
    assert.deepEqual(f.reads.splice(0),[api]);
  }
  f.reply(()=>accepted('OPEN'));
  assert.match(await f.render(),/Under review/);
  assert.deepEqual(f.reads.splice(0),[api]);
  f.reply(()=>Response.json({outcome:'OPEN',submittedAt},{headers:{'Cache-Control':'private, No-Store'}}));
  assert.match(await f.render(),/Under review/);
  assert.deepEqual(f.reads,[api]);
});
