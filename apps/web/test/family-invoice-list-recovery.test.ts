import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'35f545da-a4d1-4238-89e9-'+String(n).padStart(12,'0');
const school={id:id(1),displayName:'Synthetic school',slug:'synthetic-school'};
const after=id(2), page='/workspace/'+school.id+'/my-invoices';
const member='/api/v1/me/schools', path='/api/v1/schools/'+school.id+'/my-fee-invoices';
const exact=path+'?limit=25&after='+after;
const origin='http://127.0.0.1:8080', token='synthetic-family-invoice-actor';
const invoice={id:id(3),reference:'PRIVATE-FIXTURE-INVOICE',studentName:'Private synthetic learner',
  issuedAt:'2026-11-26T10:00:00Z',currency:'KWD',currencyMinorDigits:3,totalMinor:1234};
const denied=new Error('Synthetic not found'), redirected=new Error('Synthetic redirect');
const unexpected=new Error('Synthetic unclassified transport problem');
type Reply=()=>Response;
type Query={after?:string|string[]};

function fixture() {
  const calls:string[]=[], loaded=new Map<string,Record<string,unknown>>();
  let read:Reply=()=>Response.json([invoice]), membership:Reply=()=>Response.json([school]);
  const http:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL); assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET'); assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error'); assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member){assert.equal(url.search,'');return membership();}
    assert.equal(url.pathname,path);
    assert.deepEqual(Object.fromEntries(url.searchParams),{limit:'25',after});
    return read();
  };
  function load(file:string):Record<string,unknown>{
    const prior=loaded.get(file); if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}}; loaded.set(file,mod.exports);
    const source=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denied;},redirect(href:string){assert.equal(href,'/workspace');throw redirected;}};
      if(name==='next/link')return ({href,children,...props}:{href:string;children:ReactNode;prefetch?:boolean})=>{
        const {prefetch:_,...attrs}=props;
        return createElement('a',{...attrs,href},children);
      };
      if(!name.startsWith('.'))return external(name);
      const filePath=resolve(dirname(file),name);
      if(filePath===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      source,mod,mod.exports,http,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-invoices/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-invoices/page.tsx');
  const {familyInvoices,IncompleteFamilyInvoiceRead}=load(resolve(web,'lib/fee-invoices.ts')) as typeof import('../lib/fee-invoices.ts');
  return {calls,setRead:(value:Reply)=>{read=value;},setMembership:(value:Reply)=>{membership=value;},
    list:()=>familyInvoices(token,school.id,after),IncompleteFamilyInvoiceRead,
    render:(query:Query={after})=>Page({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup)};
}

function assertHidden(html:string){
  assert.match(html,/Issued invoice list could not be verified/);
  assert.match(html,/No invoices were shown/);
  assert.match(html,/aria-describedby="family-invoice-list-unverified-help"/);
  assert.ok(html.includes('href="'+page+'?after='+after+'">Reload this invoice page'));
  assert.doesNotMatch(html,/PRIVATE-FIXTURE-INVOICE|Private synthetic learner|KWD 1\.234|View invoice|Next page|No issued invoices are available/);
  assert.ok(!html.includes(page+'/'+invoice.id));
}
function malformedJson(){return new Response('{"private":"Private synthetic learner",broken',{headers:{'Content-Type':'application/json'}});}
function malformedSchema(){return Response.json([{...invoice,totalMinor:'Private synthetic learner'}]);}

test('malformed private invoice JSON or schema is reduced to the generic incomplete proof at the list boundary',async()=>{
  for(const read of [malformedJson,malformedSchema]){
    const f=fixture(); f.setRead(read);
    await assert.rejects(f.list(),cause=>{
      assert.ok(cause instanceof f.IncompleteFamilyInvoiceRead);
      assert.equal(cause.message,'Incomplete issued invoice proof');
      assert.equal(cause.cause,undefined);
      assert.doesNotMatch(String(cause),/Private synthetic learner|PRIVATE-FIXTURE-INVOICE/);
      return true;
    });
    assert.deepEqual(f.calls,[exact]);
  }
});

test('incomplete, malformed, or nonadvancing private pages show only a fresh exact-cursor reload',async()=>{
  const first24=Array.from({length:24},(_,i)=>({...invoice,id:id(3+i)}));
  const invalid=[
    malformedJson,malformedSchema,
    ()=>Response.json([invoice],{status:202}),
    ()=>Response.json([invoice],{status:206}),
    ()=>Response.json([invoice],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(JSON.stringify([invoice]),{headers:{'Content-Type':'text/html'}}),
    ()=>Response.json([{...invoice,id:after}]),
    ()=>Response.json([...first24,{...invoice,id:first24[23]!.id}]),
    ()=>Response.json([...first24,{...invoice,id:id(27)},{...invoice,id:id(28)}]),
  ];
  for(const read of invalid){
    const f=fixture();f.setRead(read);
    assertHidden(await f.render());assert.deepEqual(f.calls.splice(0),[member,exact]);
    f.setRead(()=>Response.json([invoice]));
    const fresh=await f.render();
    assert.match(fresh,/PRIVATE-FIXTURE-INVOICE.*Private synthetic learner/);
    assert.match(fresh,/KWD 1\.234/);
    assert.ok(fresh.includes(page+'/'+invoice.id+'?invoiceAfter='+after));
    assert.doesNotMatch(fresh,/Issued invoice list could not be verified/);
    assert.deepEqual(f.calls,[member,exact]);
  }
});

test('only typed temporary list failures become a neutral reload; a verified empty page is distinct',async()=>{
  const reads=[
    ...[502,503,504].map(status=>()=>new Response(null,{status})),
    ()=>{throw new DOMException('Private synthetic timeout value','TimeoutError');},
  ];
  for(const read of reads){
    const f=fixture();f.setRead(read);
    assertHidden(await f.render());assert.deepEqual(f.calls.splice(0),[member,exact]);
    f.setRead(()=>Response.json([]));
    const empty=await f.render();
    assert.match(empty,/No issued invoices are available/);
    assert.doesNotMatch(empty,/Issued invoice list could not be verified|View invoice|PRIVATE-FIXTURE-INVOICE|Private synthetic learner/);
    assert.deepEqual(f.calls,[member,exact]);
  }
});

test('authorization, missing membership, invalid cursor, and unknown list failures retain their existing handling',async()=>{
  for(const [status,expected] of [[401,redirected],[403,denied],[404,denied]] as const){
    const f=fixture();f.setRead(()=>new Response(null,{status}));
    await assert.rejects(f.render(),cause=>cause===expected);
    assert.deepEqual(f.calls,[member,exact]);
  }
  const unlinked=fixture();unlinked.setMembership(()=>Response.json([]));
  await assert.rejects(unlinked.render(),cause=>cause===denied);
  assert.deepEqual(unlinked.calls,[member]);
  const invalid=fixture();
  for(const query of [{after:[after,after]},{after:'../invoice'}])
    await assert.rejects(invalid.render(query),cause=>cause===denied);
  assert.deepEqual(invalid.calls,[]);
  const unknown=fixture();unknown.setRead(()=>{throw unexpected;});
  await assert.rejects(unknown.render(),cause=>cause===unexpected);
  assert.deepEqual(unknown.calls,[member,exact]);
  for(const status of [400,500]){
    const f=fixture();f.setRead(()=>new Response(null,{status}));
    await assert.rejects(f.render(),{status});assert.deepEqual(f.calls,[member,exact]);
  }
});
