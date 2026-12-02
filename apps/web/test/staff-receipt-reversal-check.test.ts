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
const id = (n:number) => '75c78a30-ba28-4554-8325-' + String(n).padStart(12,'0');
const schoolId = id(21), invoiceId = id(22), payment = id(31), after = id(30);
const reference = 'RCPT-' + payment.replaceAll('-','').toUpperCase();
const successor = id(32);
const origin = 'http://127.0.0.1:8080', token = 'synthetic-fees-reader';
const base = '/workspace/' + schoolId + '/fees/invoices';
const route = base + '/' + invoiceId + '/recorded-payments/check/' + reference;
const api = '/api/v1/schools/' + schoolId + '/fee-invoices/' + invoiceId + '/recorded-payments?limit=1&after=' + after;
const recorded = '2026-11-30T11:12:13+05:30';
const absent = new Error('synthetic denied');
type Params = {schoolId:string;invoiceId:string;receipt:string};

const receipt = (reversed:boolean,actual=payment) => ({
  id:actual,receiptReference:'RCPT-'+actual.replaceAll('-','').toUpperCase(),reversed,
  reversedAt:reversed?recorded:null,amountMinor:925,method:'CASH',receivedOn:'2026-11-29',createdAt:'2026-11-29T10:00:00Z',
});
const aggregate = (payments:unknown[], currency='INR') => ({
  balance:{currency,currencyMinorDigits:2,invoiceMinor:5000,recordedMinor:2500,remainingMinor:2500},payments,
});
const native = (body:unknown) => Response.json(body,{headers:{'Cache-Control':'no-store'}});

function fixture() {
  const modules = new Map<string,Record<string,unknown>>();
  const reads:string[] = [];
  let enabled = true, invoiceState = 'ISSUED';
  const review:unknown[]=[];
  let next:()=>Response=()=>native(aggregate([receipt(true)]));
  let writeError:number|'lost'|undefined;
  const fetchMock:typeof fetch = async (url,init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.pathname+url.search,api);
    assert.equal(init?.method,'GET');assert.equal(init?.cache,'no-store');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
    reads.push(url.pathname+url.search);
    return next();
  };
  function load(file:string):Record<string,unknown> {
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,
      reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,
        jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw absent;}};
      if(name==='next/cache')return {revalidatePath:(path:string)=>review.push(['revalidate',path])};
      if(!name.startsWith('.'))return external(name);
      const to=resolve(dirname(file),name);
      if(to===resolve(web,'lib/academic-view'))return {academicView:async(p:Promise<unknown>)=>{
        try{return await p;}catch(cause){if([401,403,404].includes((cause as {status:number}).status))throw absent;throw cause;}
      }};
      if(to===resolve(web,'lib/fee-invoices'))return {staffInvoice:async(t:string,s:string,i:string,opt:unknown)=>{
        assert.deepEqual([t,s,i,opt],[token,schoolId,invoiceId,{requireCompleteResponse:true}]);
        return {invoice:{id:invoiceId,state:invoiceState,currency:'INR',currencyMinorDigits:2},totalMinor:5000};
      }};
      if(to===resolve(web,'app/workspace/[schoolId]/fees/invoices/access'))return {invoiceAccess:async(s:string)=>{
        if(!enabled||s!==schoolId)throw absent;
        return {school:{id:schoolId,displayName:'Synthetic school'},token,base};
      }};
      if(to===resolve(web,'app/workspace/[schoolId]/fees/frame'))return {FeeFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(to===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='./access'&&file.endsWith('/recorded-payments/actions.ts'))
        return {offlineLedgerAccess:async(_s:string,_i:string,grant:string)=>{
          assert.equal(grant,'reverse');return {token,school:{id:schoolId},invoice:{id:invoiceId},ledgerUrl:base+'/'+invoiceId+'/recorded-payments'};
        }};
      if(to===resolve(web,'lib/recorded-fee-payments')&&file.endsWith('/recorded-payments/actions.ts'))return {
        reverseRecordedFee:async(...args:unknown[])=>{
          review.push(['write',...args]);
          if(writeError==='lost')throw Error('Synthetic network failure');
          if(writeError){
            const {ApiError}=load(resolve(web,'lib/api.ts')) as {ApiError:new(status:number)=>Error};
            throw new ApiError(writeError);
          }
          return receipt(true);
        },
      };
      return load([to,to+'.ts',to+'.tsx'].find(existsSync)??to);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchMock,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const root='app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/';
  const {default:Page}=load(resolve(web,root+'check/[receipt]/page.tsx')) as {
    default:(props:{params:Promise<Params>})=>Promise<ReactNode>;
  };
  const {reverseReceivedPayment}=load(resolve(web,root+'actions.ts')) as {
    reverseReceivedPayment:(s:string,i:string,p:string,d:FormData)=>Promise<{ok:boolean;review?:true}>;
  };
  return {reads,review,reply:(f:()=>Response)=>{next=f;},deny:()=>{enabled=false;},unissued:()=>{invoiceState='DRAFT';},
    failWrite:(status:number|'lost')=>{writeError=status;},reverse:()=>{
      const form=new FormData();form.set('reason','Synthetic duplicate');form.set('confirmed','yes');
      return reverseReceivedPayment(schoolId,invoiceId,payment,form);
    },
    render:(params:Params={schoolId,invoiceId,receipt:reference})=>Page({params:Promise.resolve(params)}).then(node=>renderToStaticMarkup(node))};
}

test('staff checks one exact recorded receipt without exposing money, origin, reason, actions or refund',async()=>{
  const f=fixture();
  for(const reversed of [true,false]){
    f.reply(()=>native(aggregate([receipt(reversed)])));
    const html=await f.render();
    assert.ok(html.includes(reference));
    assert.ok(html.includes(reversed?'Reversed in the ledger.':'No reversal is recorded for this receipt.'));
    assert.equal(html.includes(recorded),reversed);
    assert.match(html,/not a confirmation of any earlier attempt/);
    assert.doesNotMatch(html,/Confirm ledger reversal|<form|9\.25|Cash|Synthetic duplicate/);
    assert.ok(html.includes('href="'+route+'">Check this receipt again'));
    assert.deepEqual(f.reads.splice(0),[api]);
  }
});

test('staff exact read is denied for another receipt, missing invoice grant or stale issuance',async()=>{
  const f=fixture();
  f.reply(()=>native(aggregate([receipt(true,successor)])));
  await assert.rejects(f.render(),absent);
  assert.deepEqual(f.reads.splice(0),[api]);
  f.reply(()=>new Response(null,{status:403}));
  await assert.rejects(f.render(),absent);
  assert.deepEqual(f.reads.splice(0),[api]);
  const revoked=fixture();revoked.deny();await assert.rejects(revoked.render(),absent);
  const draft=fixture();draft.unissued();await assert.rejects(draft.render(),absent);
  await assert.rejects(f.render({schoolId,invoiceId,receipt:'RCPT-'+'0'.repeat(32)}),absent);
  assert.deepEqual([...revoked.reads,...draft.reads,...f.reads],[]);
});

test('partial, mismatched or unavailable exact read hides receipt and outcome but supports a manual read retry',async()=>{
  const f=fixture();
  for(const reply of [
    ()=>new Response(null,{status:503}),
    ()=>Response.json(aggregate([receipt(true)])),
    ()=>Response.json(aggregate([receipt(true)]),{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>native(aggregate([receipt(true),receipt(true,successor)])),
    ()=>native(aggregate([receipt(true)],'USD')),
  ]){
    f.reply(reply);
    const html=await f.render();
    assert.match(html,/We couldn’t verify the current reversal status/);
    assert.doesNotMatch(html,/<code>|Reversed in the ledger|No reversal is recorded|<form/);
    assert.ok(html.includes('href="'+route+'">Check this receipt again'));
    assert.deepEqual(f.reads.splice(0),[api]);
  }
});

test('a 409 or unknown reversal asks for review and does not revalidate or retry any mutation',async()=>{
  for(const status of [409,'lost'] as const){
    const f=fixture();f.failWrite(status);
    const result=await f.reverse();
    assert.equal(result.ok,false);
    assert.equal(result.review,true);
    assert.deepEqual(f.review,[['write',token,schoolId,invoiceId,payment,'Synthetic duplicate']]);
    assert.deepEqual(f.reads,[]);
  }
});
