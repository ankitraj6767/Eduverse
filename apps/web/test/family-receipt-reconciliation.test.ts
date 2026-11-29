import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'decfa54b-0c31-40cf-acaa-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const invoice={id:id(2),reference:'INV-SYNTHETIC',currency:'KWD',currencyMinorDigits:3,
  issuedAt:'2026-11-28T07:30:00Z',studentName:'Synthetic student',totalMinor:1234};
const receipt=(n:number,amountMinor:number,reversed=false)=>({id:id(n),receiptReference:'RCPT-'+id(n).replaceAll('-','').toUpperCase(),
  method:'CHEQUE',receivedOn:'2026-11-28',amountMinor,reversed});
const memberApi='/api/v1/me/schools';
const invoiceApi='/api/v1/schools/'+school.id+'/my-fee-invoices/'+invoice.id;
const receiptApi=invoiceApi+'/recorded-payments';
const token='synthetic-guardian',origin='http://127.0.0.1:8080';
const denied=new Error('Synthetic not found');

function fixture({recordedMinor,payments,invoiceStatus=200,invoiceOverride=invoice}:{
  recordedMinor:number;payments:ReturnType<typeof receipt>[];invoiceStatus?:number;invoiceOverride?:typeof invoice;
}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async (url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===memberApi)return Response.json([{...school,permissions:[]}]);
    if(path===invoiceApi)return invoiceStatus!==200?new Response(null,{status:invoiceStatus}):
      Response.json({invoice:invoiceOverride,lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]});
    assert.equal(path,receiptApi);
    return Response.json({balance:{currency:invoice.currency,currencyMinorDigits:invoice.currencyMinorDigits,invoiceMinor:1234,
      recordedMinor,remainingMinor:1234-recordedMinor},payments});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>
        createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {totals:'totals',list:'list',receipt:'receipt'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/my-invoices/[invoiceId]/receipts/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string;invoiceId:string}>;
      searchParams:Promise<{after?:string|string[]}>})=>Promise<ReactNode>;
  };
  return {calls,async render(after?:string|string[]){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),
      searchParams:Promise.resolve({after})}));
  }};
}

test('authorized first-page receipt screen renders exactly matching active minor units; reversals stay visible but do not count',async()=>{
  const f=fixture({recordedMinor:500,payments:[receipt(11,500),receipt(12,200,true)]});
  const html=await f.render();
  assert.match(html,/<dt>Recorded payments<\/dt><dd>KWD 0\.500<\/dd>/);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 0\.734<\/dd>/);
  assert.match(html,/<dd>Reversed<\/dd>/);
  assert.match(html,/does not collect payments or issue refunds/);
  assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25'}}]);
});

test('the real screen rejects both smaller and larger recorded totals on a complete first page instead of showing contradictory amounts',async()=>{
  for(const recordedMinor of [499,501]){
    const f=fixture({recordedMinor,payments:[receipt(11,500),receipt(12,200,true)]});
    await assert.rejects(f.render(),/Unexpected receipts for this invoice or page/);
    assert.deepEqual(f.calls.map(({path})=>path),[memberApi,invoiceApi,receiptApi]);
  }
});

test('on a later page the invoice-wide total may exceed the page subtotal, but cannot be below it',async()=>{
  const after=id(10),ok=fixture({recordedMinor:500,payments:[receipt(11,300)]});
  assert.match(await ok.render(after),/First receipt page/);
  assert.deepEqual(ok.calls.at(-1),{path:receiptApi,query:{limit:'25',after}});
  const incorrect=fixture({recordedMinor:299,payments:[receipt(11,300)]});
  await assert.rejects(incorrect.render(after),/Unexpected receipts for this invoice or page/);
});

test('invalid cursor, exact invoice denial or identity mismatch never requests the ledger',async()=>{
  const f=fixture({recordedMinor:0,payments:[]});
  await assert.rejects(f.render([id(10),id(11)]),denied);
  assert.deepEqual(f.calls,[]);
  const unlinked=fixture({recordedMinor:0,payments:[],invoiceStatus:403});
  await assert.rejects(unlinked.render(),denied);
  assert.deepEqual(unlinked.calls.map(({path})=>path),[memberApi,invoiceApi]);
  const mismatched=fixture({recordedMinor:0,payments:[],invoiceOverride:{...invoice,id:id(3)}});
  await assert.rejects(mismatched.render(),/Unexpected family invoice/);
  assert.deepEqual(mismatched.calls.map(({path})=>path),[memberApi,invoiceApi]);
});

test('a reconciled ledger only displays receipt references that belong to those exact payments',async()=>{
  const recorded=receipt(11,500),reversed=receipt(12,200,true);
  const correct=fixture({recordedMinor:500,payments:[recorded,reversed]});
  const html=await correct.render();
  assert.match(html,new RegExp('<dd>'+recorded.receiptReference+'</dd>'));
  assert.match(html,new RegExp('<dd>'+reversed.receiptReference+'</dd>'));
  const crossWired=[
    {...recorded,receiptReference:reversed.receiptReference},
    {...reversed,receiptReference:recorded.receiptReference},
  ];
  // Individually valid and different reference strings, exact amount/ledger and UUID order,
  // but they would tell the guardian to quote the wrong receipt to the school.
  const fail=fixture({recordedMinor:500,payments:crossWired});
  await assert.rejects(fail.render(),/Receipt reference must match the recorded payment/);
  assert.deepEqual(fail.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25'}}]);
});

test('a copied receipt reference in lookahead cannot advertise a next page',async()=>{
  const rows=Array.from({length:25},(_,i)=>receipt(i+11,1));
  const valid=fixture({recordedMinor:25,payments:rows});
  const html=await valid.render();
  assert.match(html,new RegExp('after='+rows[23].id+'">Next receipt page'));
  assert.doesNotMatch(html,new RegExp(rows[24].receiptReference));
  rows[24]={...rows[24],receiptReference:rows[23].receiptReference};
  await assert.rejects(fixture({recordedMinor:25,payments:rows}).render(),/Receipt reference must match the recorded payment/);
});
