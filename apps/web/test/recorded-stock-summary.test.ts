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
import {sealStockRegister,openStockRegister} from '../lib/stock-register-ticket.ts';
import {recordedStockSummary,stockSummaryWindow,stockSummaryApiPath,exactStockSummary} from '../lib/recorded-stock-summary-contracts.ts';
const id=(n:number)=>'af240000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),itemId:id(2)},window={from:'2001-01-02',to:'2001-01-04'};
const answer={...scope,...window,unitLabel:'piece',days:[{day:window.from,receiptCount:2,receivedQuantity:9,usedCount:1,usedQuantity:4},
 {day:window.to,receiptCount:0,receivedQuantity:0,usedCount:1,usedQuantity:5}]};
const path=stockSummaryApiPath(scope,window),members='/api/v1/me/schools',token='synthetic-stock-reader',headers={'Cache-Control':'no-store'},
 web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
type Options={grants?:string[];member?:(n:number)=>Response;reply?:()=>Response;current?:()=>string};
async function fixture(opts:Options={}){
 const key=new Uint8Array(32).fill(44),selection=await sealStockRegister(key,token,scope.schoolId,{kind:'ledger',item:scope.itemId,after:3});
 const wrong=await sealStockRegister(key,token,scope.schoolId,{kind:'item',item:scope.itemId});
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
  assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
  assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
  const p=input.pathname+input.search;calls.push(p);
  if(p===members)return opts.member?.(++membershipCalls)??Response.json([{id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:opts.grants??['inventory.stock.read']}]);
  assert.equal(p,path);return opts.reply?.()??Response.json(answer,{headers});
 };
 function load(file:string):Record<string,unknown>{
  if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?.()??token,key:()=>key};
  if(file.endsWith('/lib/stock-register-ticket.ts'))return {openStockRegister,sealStockRegister};
  const cached=modules.get(file);if(cached)return cached;
  const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
    jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
  compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
   if(name==='server-only')return {};
   if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
   if(name==='next/link')return ({children,...attrs}:{children?:ReactNode;href:string})=>createElement('a',attrs,children);
   if(name.endsWith('.module.css'))return {};
   if(!name.startsWith('.'))return external(name);
   const local=resolve(dirname(file),name);
   for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
   throw Error('Unexpected dependency '+name);
  },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
  return mod.exports;
 }
 async function render(query:Record<string,string|string[]|undefined>={...window},schoolId=scope.schoolId){
  const page=load(resolve(web,'app/workspace/[schoolId]/inventory-stock/movement-summary/page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
  return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve({selection,...query})}));
 }
 return {render,calls,selection,wrong};
}
test('exact historical stock counts and quantities are not net or inferred current balances',()=>{
 assert.equal(stockSummaryWindow.safeParse({from:'2001-01-01',to:'2001-01-31'}).success,true);
 assert.equal(stockSummaryWindow.safeParse({from:'2001-01-01',to:'2001-02-01'}).success,false);
 const parsed=recordedStockSummary.parse(answer);assert.equal(exactStockSummary(scope,window,parsed),true);
 assert.equal(exactStockSummary({...scope,itemId:id(3)},window,parsed),false);
 for(const days of [[...answer.days].reverse(),[answer.days[0],answer.days[0]],[{...answer.days[0],receivedQuantity:1}],
   [{...answer.days[0],receiptCount:0}],[{...answer.days[0],actorSubject:'private'}],[{...answer.days[0],currentQuantity:9}]])
  assert.equal(recordedStockSummary.safeParse({...answer,days}).success,false);
});
test('exact ledger ticket opens only aggregate GET for explicit date range, no inferred missing day',async()=>{
 const f=await fixture(),html=await f.render();assert.match(html,/Recorded unit: piece/);assert.match(html,/<td>9 piece<\/td>/);
 assert.match(html,/<td>4 piece<\/td>/);assert.doesNotMatch(html,/<time[^>]*>2001-01-03/);
 assert.deepEqual(f.calls,[members,path,members]);assert.ok(!html.includes(scope.itemId));
 const none=await fixture({reply:()=>Response.json({...answer,days:[]},{headers})});assert.match(await none.render(),/No recorded movements were returned/);
 const blank=await fixture();assert.doesNotMatch(await blank.render({}),/Recorded unit/);assert.deepEqual(blank.calls,[members]);
 const invalid=await fixture();assert.match(await invalid.render({...window,to:[window.to,window.to]}),/No summary was requested/);assert.deepEqual(invalid.calls,[members]);
 const foreign=await fixture();await assert.rejects(()=>foreign.render(window,id(3)),/not found/);assert.deepEqual(foreign.calls,[]);
 const otherKind=await fixture();await assert.rejects(()=>otherKind.render({...window,selection:otherKind.wrong}),/not found/);assert.deepEqual(otherKind.calls,[]);
});
test('manage alone and late permission loss, duplicate membership, or switched session deny counts',async()=>{
 const denied=await fixture({grants:['inventory.stock.manage']});await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members]);
 const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['inventory.stock.read']};
 const late=await fixture({member:n=>Response.json(n===1?[member]:[{...member,permissions:[]}])});
 await assert.rejects(()=>late.render(),/not found/);assert.deepEqual(late.calls,[members,path,members]);
 const dup=await fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 let actor=token;const swapped=await fixture({current:()=>actor,reply:()=>{actor='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swapped.render(),/not found/);assert.deepEqual(swapped.calls,[members,path]);
});
test('strict private wire rejects lost scope, fields, range and numeric framing without rendering movements',async()=>{
 for(const reply of [
   ()=>Response.json({...answer,itemId:id(3)},{headers}),
   ()=>Response.json({...answer,openingBalance:100},{headers}),
   ()=>Response.json(answer),
   ()=>Response.json(answer,{status:206,headers}),
   ()=>new Response(JSON.stringify(answer).replace('"receivedQuantity":9','"receivedQuantity":9.0'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer).replace('"receivedQuantity":9','"receivedQuantity":9,"receivedQuantity":10'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
 ]){
   const f=await fixture({reply}),html=await f.render();assert.doesNotMatch(html,/Recorded unit/);assert.match(html,/No movements are shown/);
 }
 for(const status of [403,404])await assert.rejects(async()=> (await fixture({reply:()=>new Response(null,{status})})).render(),/not found/);
 for(const status of [400,409,422])assert.match(await (await fixture({reply:()=>new Response(null,{status})})).render(),/No movements are shown/);
});
