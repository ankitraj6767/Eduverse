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
import {receiptCohortResult,receiptCohortWindow,receiptCohortApiPath,receiptCohortTotals,exactReceiptAmount} from '../lib/recorded-fee-receipt-summary-contracts.ts';


const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const schoolId=id(1),window={from:'2001-01-02',to:'2001-01-04',currency:'KWD'};
const day={receivedOn:window.from,grossCount:2,grossMinor:'18014398509481982',currentlyReversedCount:1,currentlyReversedMinor:'9007199254740991',currentlyActiveCount:1,currentlyActiveMinor:'9007199254740991'};
const answer={schoolId,...window,currencyMinorDigits:3,schoolToday:new Date().toISOString().slice(0,10),timezone:'UTC',days:[day]};
const path=receiptCohortApiPath(schoolId,window),members='/api/v1/me/schools';
const headers={'Cache-Control':'no-store'},token='synthetic-fees-reader',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const member={id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['fees.read']};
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
 async function render(query:Record<string,string|string[]|undefined>=window){
   const page=load(resolve(web,'app/workspace/[schoolId]/fees/recorded-receipt-summary/page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}
test('exact scoped currency and historical dates, bounded counts and arbitrary precision amounts',()=>{
 assert.equal(receiptCohortWindow.safeParse(window).success,true);
 for(const bad of [{...window,currency:'kwd'},{...window,currency:'KWD\n'},{...window,from:'2001-01-01',to:'2001-02-01'},{...window,from:'2001-02-29'},{...window,studentId:id(9)}])
  assert.equal(receiptCohortWindow.safeParse(bad).success,false);
 const valid=receiptCohortResult.parse(answer),totals=receiptCohortTotals(valid);
 assert.equal(totals.grossMinor,18014398509481982n);assert.equal(totals.currentlyReversedMinor,9007199254740991n);
 assert.equal(exactReceiptAmount(String(totals.grossMinor),3),'18014398509481.982');
 assert.equal(exactReceiptAmount('5',2),'0.05');assert.equal(exactReceiptAmount('500',0),'500');
 for(const bad of [{...day,grossMinor:'1e3'},{...day,grossMinor:'abc'},{...day,grossMinor:'0001'},{...day,grossCount:3},{...day,currentlyReversedMinor:'0'},{...day,studentId:id(8)}])
  assert.equal(receiptCohortResult.safeParse({...answer,days:[bad]}).success,false);
 assert.equal(receiptCohortResult.safeParse({...answer,days:[day,day]}).success,false);
});
test('exact fee read authority shows current received-on cohort; explicit range only, missing days omitted',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/KWD 18014398509481.982/);assert.match(html,/Currently reversed amount/);assert.match(html,/Currently active amount/);
 assert.match(html,/id="checking-current-report-access"/);assert.match(html,/not income, cash or bank balance/i);
 assert.doesNotMatch(html,/<time[^>]*>2001-01-03/);assert.deepEqual(f.calls,[members,path,members]);
 const empty=fixture({reply:()=>Response.json({...answer,days:[]},{headers})});assert.match(await empty.render(),/does not establish that no money was received/);
 const blank=fixture();assert.doesNotMatch(await blank.render({}),/KWD 18014398509481.982/);assert.deepEqual(blank.calls,[members]);
 const invalid=fixture();assert.match(await invalid.render({...window,currency:['KWD','KWD']}),/No report was requested/);assert.deepEqual(invalid.calls,[members]);
 const denied=fixture({member:()=>Response.json([{...member,permissions:['fees.payments.record','fees.manage']}])});
 await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members]);
});
test('malformed, incomplete or stale exact report private body never shows totals or implied zero',async()=>{
 for(const reply of [
  ()=>Response.json({...answer,schoolId:id(9)},{headers}),
  ()=>Response.json({...answer,currency:'INR'},{headers}),
  ()=>Response.json({...answer,schoolToday:window.to},{headers}),
  ()=>Response.json({...answer,timezone:'Mars/Phobos'},{headers}),
  ()=>Response.json({...answer,days:[{...day,receiptReference:'private'}]},{headers}),
  ()=>Response.json(answer),
  ()=>Response.json(answer,{status:206,headers}),
  ()=>new Response(JSON.stringify(answer).replace('"grossCount":2','"grossCount":2e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer).replace('"grossCount":2','"grossCount":1,"grossCount":2'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
  ()=>new Response(null,{status:409}),
 ]){
   const f=fixture({reply});const html=await f.render();assert.doesNotMatch(html,/KWD 18014398509481.982|No recorded receipt entries were returned/);assert.match(html,/No totals or partial results are shown/);
 }
 for(const status of [403,404])await assert.rejects(()=>fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
 let current=token;const swap=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swap.render(),/not found/);assert.deepEqual(swap.calls,[members,path]);
 const lost=fixture({member:n=>Response.json(n===1?[member]:[])});await assert.rejects(()=>lost.render(),/not found/);
 assert.deepEqual(lost.calls,[members,path,members]);
 const dup=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 const alias=fixture({member:()=>Response.json([member,{...member,id:id(8)},{...member,id:id(8).toUpperCase()}])});
 await assert.rejects(()=>alias.render(),/not found/);assert.deepEqual(alias.calls,[members]);
});
