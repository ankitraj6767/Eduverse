import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {InvoiceState} from '../app/workspace/[schoolId]/fees/invoices/actions';
import type {InvoicePairObservation} from '../lib/staff-fee-invoice-pair-contracts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'dc07f931-d9a4-4e99-89f2-'+String(n).padStart(12,'0');
const pair={schoolId:id(1),planId:id(2),studentId:id(3)},invoiceId=id(4),origin='http://127.0.0.1:8080',token='synthetic-fee-issuer';
const member='/api/v1/me/schools',path='/api/v1/schools/'+pair.schoolId+'/fee-plans/'+pair.planId+'/draft-invoices/'+pair.studentId;
const destination='/workspace/'+pair.schoolId+'/fees/invoices/'+invoiceId;
const privateHeaders={'Cache-Control':'no-store','X-Eduverse-Fee-Invoice-Pair-Scope':'current-v1'};
const locator={...pair,invoiceId};
const issued={invoice:{id:invoiceId,planId:pair.planId,studentId:pair.studentId,reference:'Synthetic reference',currency:'INR',currencyMinorDigits:2,state:'DRAFT',revision:0,createdAt:'2026-11-26T08:00:00Z',issuedAt:null},
  lines:[{label:'Synthetic fee',dueOn:'2026-11-30',amountMinor:100}],totalMinor:100};
function fixture({lost=false,writeStatus=200,lookup,permissions=['fees.read','fees.issue'],loseAt=0,tokenAt=0,requestOrigin=origin}:{
  lost?:boolean;writeStatus?:number;lookup?:()=>Response;permissions?:string[];loseAt?:number;tokenAt?:number;requestOrigin?:string;
}={}){
  let memberReads=0,sessions=0,writes=0;
  let mounted:InvoiceState={kind:'idle'},seen:InvoicePairObservation|undefined,hook=0;
  let reduce:((previous:InvoiceState,form:FormData)=>Promise<InvoiceState>)|undefined;
  const calls:string[]=[],refreshes:string[]=[],cache=new Map<string,Record<string,unknown>>();
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(options?.method+' '+url.pathname);
    if(url.pathname===member){
      memberReads++;assert.equal(options?.method,'GET');
      return Response.json([{id:pair.schoolId,slug:'synthetic-fees',displayName:'Synthetic school',permissions:memberReads===loseAt?['fees.read']:permissions}],{headers:privateHeaders});
    }
    assert.equal(url.pathname,path);
    if(options?.method==='GET'){assert.equal(options.body,undefined);return lookup?.()??Response.json(locator,{headers:privateHeaders});}
    assert.equal(options?.method,'PUT');writes++;
    assert.deepEqual(JSON.parse(String(options?.body)),{expectedPlanRevision:0});
    if(lost)throw new TypeError('Synthetic lost response');
    return Response.json(issued,{status:writeStatus});
  };
  function load(file:string):Record<string,unknown>{
    const known=cache.get(file);if(known)return known;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};cache.set(file,m.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='react'&&file.endsWith('/invoices/new/form.tsx'))return {
        useSyncExternalStore:()=>true,useEffect:()=>{},useRef:(value:unknown)=>({current:value}),
        useState:(seed:unknown)=>[hook++===0?seen:seed,()=>{}],
        useActionState:(callback:typeof reduce)=>{reduce=callback;return [mounted,()=>{},false];},
      };
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='next/cache')return {revalidatePath:(p:string)=>refreshes.push(p)};
      if(name==='next/navigation')return {redirect:(p:string)=>{throw new Error('redirect:'+p);}};
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>++sessions===tokenAt?'other-token':token,appOrigin:()=>origin};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(importer,m,m.exports,transport,{env:{EDUVERSE_API_ORIGIN:origin}});
    return m.exports;
  }
  const actions=load(resolve(web,'app/workspace/[schoolId]/fees/invoices/actions.ts')) as {
    generateDraft:(school:string,plan:string,form:FormData)=>Promise<InvoiceState>;
    checkDraftPair:(raw:unknown)=>Promise<InvoicePairObservation>;
  };
  const Form=load(resolve(web,'app/workspace/[schoolId]/fees/invoices/new/form.tsx')).GenerateDraftForm as (p:{
    schoolId:string;plan:{id:string;label:string;revision:number};candidates:null;
  })=>ReactNode;
  return {calls,refreshes,writes:()=>writes,
    render:(state:InvoiceState,observation?:InvoicePairObservation)=>{mounted=state;seen=observation;hook=0;return renderToStaticMarkup(createElement(Form,{schoolId:pair.schoolId,plan:{id:pair.planId,label:'Synthetic plan',revision:0},candidates:null}));},
    queued:async()=>{assert.ok(reduce);const f=new FormData();f.set('studentId',pair.studentId);f.set('expectedPlanRevision','0');f.set('confirm','on');return reduce(mounted,f);},
    check:(raw:unknown=pair)=>actions.checkDraftPair(raw),generate:(confirmed=true)=>{
    const f=new FormData();f.set('studentId',pair.studentId);f.set('expectedPlanRevision','0');if(confirmed)f.set('confirm','on');
    return actions.generateDraft(pair.schoolId,pair.planId,f);
  }};
}
test('exact existing successful generation retains its redirect and never invokes the pair read',async()=>{
  const f=fixture();await assert.rejects(f.generate(),new Error('redirect:'+destination));
  assert.deepEqual(f.calls,['GET '+member,'PUT '+path]);assert.equal(f.writes(),1);
  const no=fixture();assert.equal((await no.generate(false)).kind,'error');assert.equal(no.writes(),0);
});
test('lost or partial draft acknowledgement locks exact submitted pair; deliberate current observation never retries PUT',async()=>{
  for(const options of [{lost:true},{writeStatus:202},{writeStatus:206}]){
    const f=fixture(options),state=await f.generate();
    assert.equal(state.kind,'unconfirmed');assert.deepEqual(state.pair,pair);assert.equal(f.writes(),1);
    assert.deepEqual(f.calls,['GET '+member,'PUT '+path]);
    assert.deepEqual(await f.check(state.pair),{kind:'found',invoiceId});
    assert.deepEqual(f.calls,['GET '+member,'PUT '+path,'GET '+member,'GET '+path,'GET '+member]);
    assert.equal(f.writes(),1);assert.deepEqual(f.refreshes,[]);
  }
});
test('marked actually empty private absence is only a point observation; generic or malformed absence is unavailable',async()=>{
  const empty=fixture({lookup:()=>new Response(null,{status:404,headers:privateHeaders})});
  assert.deepEqual(await empty.check(),{kind:'absent'});assert.equal(empty.writes(),0);
  for(const bad of [
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store'}}),
    ()=>new Response('{}',{status:404,headers:privateHeaders}),
    ()=>new Response(null,{status:404,headers:{...privateHeaders,'Cache-Control':'public, no-store'}}),
    ()=>new Response(null,{status:404,headers:{...privateHeaders,'Content-Length':'1'}}),
    ()=>new Response(null,{status:403,headers:privateHeaders}),
  ]){
    const f=fixture({lookup:bad});assert.deepEqual(await f.check(),{kind:'unavailable'});assert.equal(f.writes(),0);
  }
});
test('exact found locator refuses wrong pair, extra fields, duplicate keys, missing scope, partial or public response',async()=>{
  const bad=[
    ()=>Response.json({...locator,studentId:id(5)},{headers:privateHeaders}),
    ()=>Response.json({...locator,amount:100},{headers:privateHeaders}),
    ()=>new Response(JSON.stringify(locator).replace('"invoiceId":','"invoiceId":"'+invoiceId+'","invoiceId":'),{headers:{...privateHeaders,'Content-Type':'application/json'}}),
    ()=>Response.json(locator,{headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(locator,{status:206,headers:privateHeaders}),
    ()=>Response.json(locator,{headers:{...privateHeaders,'Cache-Control':'no-store, public'}}),
  ];
  for(const lookup of bad){const f=fixture({lookup});assert.equal((await f.check()).kind,'unavailable');assert.equal(f.writes(),0);}
});
test('dual current grants, exact origin and same-session reproof are necessary before returning pair observation',async()=>{
  for(const permissions of [['fees.read'],['fees.issue'],[]]){
    const f=fixture({permissions});assert.equal((await f.check()).kind,'unavailable');assert.deepEqual(f.calls,['GET '+member]);
  }
  const late=fixture({loseAt:2});assert.equal((await late.check()).kind,'unavailable');
  assert.deepEqual(late.calls,['GET '+member,'GET '+path,'GET '+member]);
  const absent=fixture({loseAt:2,lookup:()=>new Response(null,{status:404,headers:privateHeaders})});
  assert.equal((await absent.check()).kind,'unavailable');
  const rotate=fixture({tokenAt:4});assert.equal((await rotate.check()).kind,'unavailable');
  const originDenied=fixture({requestOrigin:'http://127.0.0.1:9999'});assert.equal((await originDenied.check()).kind,'unavailable');assert.equal(originDenied.calls.length,0);
  const malformed=fixture();assert.equal((await malformed.check({...pair,studentId:'not-an-id'})).kind,'unavailable');assert.equal(malformed.calls.length,0);
});

test('unconfirmed local form stays write-locked even after marked absence or a found locator; queued duplicate never calls generation',async()=>{
  const f=fixture({lost:true}),state=await f.generate();
  for(const observation of [undefined,{kind:'absent'} as const,{kind:'found',invoiceId} as const,{kind:'unavailable'} as const]){
    const html=f.render(state,observation);
    assert.match(html,/<fieldset[^>]*disabled/);
    assert.match(html,/<button[^>]*type="submit"[^>]*disabled[^>]*>Generate draft<\/button>/);
    assert.match(html,/Check exact selected invoice pair only/);
    if(observation?.kind==='found')assert.match(html,new RegExp('href="'+destination+'">Open exact observed invoice'));
    else assert.doesNotMatch(html,/Open exact observed invoice/);
    if(observation?.kind==='absent')assert.match(html,/not permission to retry the draft/);
    assert.deepEqual(await f.queued(),state);
  }
  assert.equal(f.writes(),1);
});
