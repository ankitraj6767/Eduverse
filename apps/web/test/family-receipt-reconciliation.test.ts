import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as React from 'react';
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
const invoicesApi='/api/v1/schools/'+school.id+'/my-fee-invoices';
const invoiceApi=invoicesApi+'/'+invoice.id;
const invoicesPath='/workspace/'+school.id+'/my-invoices';
const invoicePath=invoicesPath+'/'+invoice.id;
const receiptsPath=invoicePath+'/receipts';
const receiptApi=invoiceApi+'/recorded-payments';
const token='synthetic-guardian',origin='http://127.0.0.1:8080';
const denied=new Error('Synthetic not found');

function fixture({recordedMinor,payments,invoiceStatus=200,invoiceOverride=invoice,receiptTimeout=false,invoiceListReplies,exactInvoiceReplies,receiptReplies}:{
  recordedMinor:number;payments:ReturnType<typeof receipt>[];invoiceStatus?:number;invoiceOverride?:typeof invoice;receiptTimeout?:boolean;invoiceListReplies?:Response[];exactInvoiceReplies?:Response[];receiptReplies?:Response[];
}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  let linked=true, reloads=0, timeOutNextReceipt=receiptTimeout;
  let nextInvoiceError: number | Error | undefined;
  const effects:Array<()=>void|(()=>void)>=[];
  const listeners=new Set<(event:{persisted:boolean})=>void>();
  const browser={
    addEventListener:(event:string,listener:(event:{persisted:boolean})=>void)=>{
      assert.equal(event,'pageshow');
      listeners.add(listener);
    },
    removeEventListener:(event:string,listener:(event:{persisted:boolean})=>void)=>{
      assert.equal(event,'pageshow');
      assert.ok(listeners.delete(listener));
    },
    location:{reload:()=>{reloads++;}},
  };
  const runtime=resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls.tsx');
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
    if(path===invoicesApi)return linked?(invoiceListReplies?.shift()??Response.json([invoice])):Response.json([]);
    if(path===invoiceApi){
      if (linked && exactInvoiceReplies?.length) return exactInvoiceReplies.shift()!;
      if (linked && nextInvoiceError!==undefined) {
        const failure=nextInvoiceError;
        nextInvoiceError=undefined;
        if (failure instanceof Error) throw failure;
        return new Response('Private invoice precheck failed',{status:failure});
      }
      return !linked||invoiceStatus!==200?new Response(null,{status:linked?invoiceStatus:404}):
        Response.json({invoice:invoiceOverride,lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]});
    }
    assert.equal(path,receiptApi);
    if(receiptReplies?.length) return receiptReplies.shift()!;
    if(timeOutNextReceipt){
      timeOutNextReceipt=false;
      assert.ok(options?.signal instanceof AbortSignal);
      throw new DOMException('Private fixture receipt timeout','TimeoutError');
    }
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
      if(name==='react'&&file===runtime)return {...React,useEffect:(effect:()=>void|(()=>void),deps:unknown[])=>{
        assert.deepEqual(deps,[]);
        effects.push(effect);
      }};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>
        createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {totals:'totals',list:'list',receipt:'receipt'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process','window'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}},browser);
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/my-invoices/[invoiceId]/receipts/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string;invoiceId:string}>;
      searchParams:Promise<{after?:string|string[]}>})=>Promise<ReactNode>;
  };
  async function renderTarget(path:string,query:Record<string,string|string[]|undefined>={}){
    const segment=path===invoicesPath?'':path===invoicePath?'/[invoiceId]':path===receiptsPath?'/[invoiceId]/receipts':
      path===receiptsPath+'/check'?'/[invoiceId]/receipts/check':null;
    assert.notEqual(segment,null,path);
    const entry=load(resolve(web,'app/workspace/[schoolId]/my-invoices'+segment+'/page.tsx')) as typeof route;
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),
      searchParams:Promise.resolve(query)}));
  }
  return {calls,renderTarget,render:(after?:string|string[])=>renderTarget(receiptsPath,{after}),
    hydrateRestorationGuard(){
      assert.equal(effects.length,1,'each private invoice page mounts exactly one existing revalidation guard');
      return effects.shift()!();
    },
    unlink:()=>{linked=false;},
    failNextInvoice:(error:number|Error)=>{nextInvoiceError=error;},
    restore:(persisted:boolean)=>{for(const listener of listeners)listener({persisted});},
    reloads:()=>reloads,
  };
}

test('authorized first-page receipt screen renders exactly matching active minor units; reversals stay visible but do not count',async()=>{
  const f=fixture({recordedMinor:500,payments:[receipt(11,500),receipt(12,200,true)]});
  const html=await f.render();
  assert.match(html,/<dt>Payments counted toward this balance<\/dt><dd>KWD 0\.500<\/dd>/);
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
  const later=await ok.render(after);
  assert.match(later,/First receipt page/);
  assert.match(later,/<dt>Payments counted toward this balance<\/dt><dd>KWD 0\.500<\/dd>/);
  assert.match(later,/<dt>Amount<\/dt><dd>KWD 0\.300<\/dd>/);
  assert.match(later,/These totals cover the entire invoice, not just the receipts on this page\./);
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

function navigation(html:string,label:string){
  for(const match of html.matchAll(/<a\b[^>]*href="([^"]+)"[^>]*>([^<]*)<\/a>/g)){
    if(match[2]===label)return new URL(match[1]!.replaceAll('&amp;','&'),origin);
  }
  assert.fail('Missing visible link: '+label);
}
function expectNavigation(target:URL,path:string,query:Record<string,string>={}){
  assert.equal(target.origin,origin);
  assert.equal(target.pathname,path);
  assert.deepEqual(Object.fromEntries(target.searchParams),query);
}

test('guardian invoice navigation returns from receipts to the exact original invoice-list page',async()=>{
  const payments=Array.from({length:25},(_,i)=>receipt(i+11,1));
  const f=fixture({recordedMinor:25,payments}),after=id(0),invoiceAfter=after;
  const visit=(target:URL)=>f.renderTarget(target.pathname,Object.fromEntries(target.searchParams));
  const list=await f.renderTarget(invoicesPath,{after});
  const view=navigation(list,'View invoice');
  expectNavigation(view,invoicePath,{invoiceAfter});
  const detail=await visit(view);
  expectNavigation(navigation(detail,'My invoices'),invoicesPath,{after});
  const openReceipts=navigation(detail,'View recorded fee receipts');
  expectNavigation(openReceipts,receiptsPath,{invoiceAfter});
  const receipts=await visit(openReceipts);
  expectNavigation(navigation(receipts,'Back to invoice '+invoice.reference),invoicePath,{invoiceAfter});
  const backToList=navigation(receipts,'My invoices');
  expectNavigation(backToList,invoicesPath,{after});
  assert.match(await visit(backToList),/View invoice/);
  const receiptAfter=payments[23]!.id;
  expectNavigation(navigation(receipts,'Next receipt page'),receiptsPath,{invoiceAfter,after:receiptAfter});
  assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}},
    {path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25'}},
    {path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}}]);
  const later=fixture({recordedMinor:25,payments:[payments[24]!]});
  const nextPage=await later.renderTarget(receiptsPath,{invoiceAfter,after:receiptAfter});
  expectNavigation(navigation(nextPage,'First receipt page'),receiptsPath,{invoiceAfter});
  expectNavigation(navigation(nextPage,'My invoices'),invoicesPath,{after});
  assert.deepEqual(later.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25',after:receiptAfter}}]);
});

test('a receipt request deadline preserves one read-only retry and the exact invoice return, without claiming any ledger result',async()=>{
  const invoiceAfter=id(0),after=id(10);
  const options={recordedMinor:25,payments:[receipt(11,25)],receiptTimeout:true};
  const f=fixture(options);
  const query={invoiceAfter,after};
  const expected=[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:receiptApi,query:{limit:'25',after}}];
  const unavailable=await f.renderTarget(receiptsPath,query);
  assert.match(unavailable,/Receipts are temporarily unavailable/);
  assert.doesNotMatch(unavailable,/Invoice balance|Receipt history|No receipts|RCPT-|KWD|Private fixture|INV-SYNTHETIC|Synthetic student/i);
  const back=navigation(unavailable,'Back to invoice');
  expectNavigation(back,invoicePath,{invoiceAfter,receiptAfter:after});
  const retry=navigation(unavailable,'Retry receipt page');
  expectNavigation(retry,receiptsPath,query);
  assert.deepEqual(f.calls,expected);

  const restored=await f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams));
  assert.match(restored,/Receipt history/);
  assert.match(restored,new RegExp(options.payments[0]!.receiptReference));
  assert.deepEqual(f.calls,[...expected,...expected]);

  const invoice=await f.renderTarget(back.pathname,Object.fromEntries(back.searchParams));
  assert.match(invoice,/Issued invoice/);
  assert.doesNotMatch(invoice,/Receipt history|RCPT-/);
  const reopen=navigation(invoice,'View recorded fee receipts');
  expectNavigation(reopen,receiptsPath,query);
  assert.deepEqual(f.calls,[...expected,...expected,...expected.slice(0,2)]);
  const samePage=await f.renderTarget(reopen.pathname,Object.fromEntries(reopen.searchParams));
  assert.match(samePage,new RegExp(options.payments[0]!.receiptReference));
  assert.deepEqual(f.calls,[...expected,...expected,...expected.slice(0,2),...expected]);

  const revoked=fixture(options);
  await revoked.renderTarget(receiptsPath,query);
  revoked.unlink();
  await assert.rejects(revoked.renderTarget(back.pathname,Object.fromEntries(back.searchParams)),denied);
  await assert.rejects(revoked.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams)),denied);
  assert.deepEqual(revoked.calls,[...expected,...expected.slice(0,2),...expected.slice(0,2)]);
});

test('invoice return context is optional, rejects duplicate/redirect input, and cannot authorize denied invoice reads',async()=>{
  const f=fixture({recordedMinor:0,payments:[]});
  expectNavigation(navigation(await f.renderTarget(invoicesPath),'View invoice'),invoicePath);
  expectNavigation(navigation(await f.renderTarget(invoicePath),'View recorded fee receipts'),receiptsPath);
  expectNavigation(navigation(await f.renderTarget(receiptsPath),'My invoices'),invoicesPath);
  for(const path of [invoicePath,receiptsPath]){
    for(const invoiceAfter of [[id(0),id(0)],'//example.test','']){
      const invalid=fixture({recordedMinor:0,payments:[]});
      await assert.rejects(invalid.renderTarget(path,{invoiceAfter}),denied);
      assert.deepEqual(invalid.calls,[]);
    }
    const unlinked=fixture({recordedMinor:0,payments:[],invoiceStatus:403});
    await assert.rejects(unlinked.renderTarget(path,{invoiceAfter:id(0)}),denied);
    assert.deepEqual(unlinked.calls.map(({path})=>path),[memberApi,invoiceApi]);
  }
});

test('browser restoration of authorized invoice views triggers exactly one fresh access check, even after a guardian is unlinked',async()=>{
  for(const path of [invoicesPath,invoicePath,receiptsPath]){
    const f=fixture({recordedMinor:0,payments:[]});
    const original=await f.renderTarget(path);
    assert.match(original,/INV-SYNTHETIC/);
    const teardown=f.hydrateRestorationGuard();
    const verifiedReads=f.calls.slice();
    assert.equal(typeof teardown,'function');
    f.restore(false);
    assert.equal(f.reloads(),0,'initial normal pageshow must not reload');
    f.unlink();
    f.restore(true);
    assert.equal(f.reloads(),1,'a persisted restoration requests a fresh navigation');
    assert.deepEqual(f.calls,verifiedReads,'the guard itself sends no private API request');
    teardown?.();
    f.restore(true);
    assert.equal(f.reloads(),1,'leaving the view tears down its listener');
    if(path===invoicesPath){
      const fresh=await f.renderTarget(path);
      assert.doesNotMatch(fresh,/INV-SYNTHETIC|Synthetic student/);
      assert.match(fresh,/No issued invoices are available/);
      assert.deepEqual(f.calls.slice(verifiedReads.length).map(({path})=>path),[memberApi,invoicesApi]);
    }else{
      await assert.rejects(f.renderTarget(path),denied);
      assert.deepEqual(f.calls.slice(verifiedReads.length).map(({path})=>path),[memberApi,invoiceApi]);
    }
  }
});


test('zero counted payments does not imply that reversed receipts do not exist',async()=>{
  const reversed=receipt(11,200,true);
  const f=fixture({recordedMinor:0,payments:[reversed]});
  const html=await f.render();
  assert.match(html,/<dt>Payments counted toward this balance<\/dt><dd>KWD 0\.000<\/dd>/);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 1\.234<\/dd>/);
  assert.match(html,new RegExp('<dd>'+reversed.receiptReference+'</dd>'));
  assert.match(html,/<dt>Status<\/dt><dd>Reversed<\/dd>/);
  assert.match(html,/Reversed receipts are not included in the payments counted toward this balance\./);
  assert.match(html,/A reversal does not indicate that a refund was issued/);
  assert.doesNotMatch(html,/<dt>Recorded payments<|No receipts have been recorded/);
  assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25'}}]);
});

test('receipt navigation can retry a temporarily unavailable exact invoice precheck without claiming invoice access',async()=>{
  const after=receipt(34,1).id,invoiceAfter=id(0),query={invoiceAfter,after};
  const options={recordedMinor:25,payments:[receipt(35,1)]};
  const expected=[{path:memberApi,query:{}},{path:invoiceApi,query:{}}];
  for(const error of [502,503,504,new DOMException('Private invoice precheck timeout','TimeoutError')]){
    const f=fixture(options);
    const detail=await f.renderTarget(invoicePath,{invoiceAfter});
    expectNavigation(navigation(detail,'View recorded fee receipts'),receiptsPath,{invoiceAfter});
    f.failNextInvoice(error);
    const unavailable=await f.renderTarget(receiptsPath,query);
    assert.match(unavailable,/role="alert">The invoice could not be checked/);
    assert.doesNotMatch(unavailable,/Receipt history|Issued invoice|Invoice balance|Synthetic student|INV-SYNTHETIC|RCPT-|KWD|Private invoice|Back to invoice /);
    const retry=navigation(unavailable,'Retry this receipt page');
    expectNavigation(retry,receiptsPath,query);
    expectNavigation(navigation(unavailable,'My invoices'),invoicesPath,{after:invoiceAfter});
    assert.deepEqual(f.calls,[...expected,...expected]);
    const loaded=await f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams));
    assert.match(loaded,/Receipt history/);
    assert.match(loaded,new RegExp(options.payments[0]!.receiptReference));
    assert.deepEqual(f.calls,[...expected,...expected,...expected,{path:receiptApi,query:{limit:'25',after}}]);
    f.unlink();
    await assert.rejects(f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams)),denied);
    assert.deepEqual(f.calls.slice(-2),expected);
  }
});

test('receipt invoice precheck does not recover hard or unclassified invoice failures',async()=>{
  const options={recordedMinor:0,payments:[]};
  const expected=[{path:memberApi,query:{}},{path:invoiceApi,query:{}}];
  for(const invoiceStatus of [401,403,404,500]){
    const f=fixture({...options,invoiceStatus});
    await assert.rejects(f.renderTarget(receiptsPath,{invoiceAfter:id(0),after:id(34)}),
      invoiceStatus===500?{status:500}:denied);
    assert.deepEqual(f.calls,expected);
  }
});


test('family invoice list requires strictly advancing visible rows and lookahead before exposing invoice links',async()=>{
  const after=id(20);
  const rows=Array.from({length:25},(_,i)=>({...invoice,id:id(i+21),reference:'INV-LIST-'+(i+1)}));
  for(const nonadvancing of [
    [{...rows[0],id:after},...rows.slice(1)],
    [rows[1],rows[0],...rows.slice(2)],
    [...rows.slice(0,24),{...rows[23],id:rows[23]!.id.toUpperCase()}],
    [...rows.slice(0,24),{...rows[24],id:rows[22]!.id}],
  ]){
    const f=fixture({recordedMinor:0,payments:[],invoiceListReplies:[Response.json(nonadvancing),Response.json(rows)]});
    const recovery=await f.renderTarget(invoicesPath,{after});
    assert.match(recovery,/Issued invoice list could not be verified/);
    assert.doesNotMatch(recovery,/INV-LIST|Synthetic student|KWD 1.234|Next page|View invoice|No issued invoices/);
    const retry=navigation(recovery,'Reload this invoice page');
    expectNavigation(retry,invoicesPath,{after});
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}}]);
    const verified=await f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams));
    assert.match(verified,/INV-LIST-24/);
    assert.doesNotMatch(verified,/INV-LIST-25/);
    expectNavigation(navigation(verified,'Next page'),invoicesPath,{after:rows[23]!.id});
    expectNavigation(navigation(verified,'View invoice'),invoicesPath+'/'+rows[0]!.id,{invoiceAfter:after});
    assert.deepEqual(f.calls.slice(-2),[{path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}}]);
  }
});


test('on family invoice listing, authorization and genuinely empty pages remain distinct from bad ordering',async()=>{
  const after=id(20);
  const empty=fixture({recordedMinor:0,payments:[],invoiceListReplies:[Response.json([])]});
  const html=await empty.renderTarget(invoicesPath,{after});
  assert.match(html,/No issued invoices are available/);
  assert.doesNotMatch(html,/Reload this invoice page/);
  expectNavigation(navigation(html,'First page'),invoicesPath);
  const invalidQuery=fixture({recordedMinor:0,payments:[]});
  await assert.rejects(invalidQuery.renderTarget(invoicesPath,{after:[after,after]}),denied);
  assert.deepEqual(invalidQuery.calls,[]);
  for(const status of [401,403,404,500]){
    const f=fixture({recordedMinor:0,payments:[],invoiceListReplies:[new Response(null,{status})]});
    await assert.rejects(f.renderTarget(invoicesPath,{after}),status===500?{status}:denied);
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}}]);
  }
  const verifiedRow={...invoice,id:id(21),reference:'INV-LIST-RECOVERED'};
  for(const failed of [new Response(null,{status:503}),Response.json({diagnostic:'invalid family list'})]){
    const f=fixture({recordedMinor:0,payments:[],invoiceListReplies:[failed,Response.json([verifiedRow])]});
    const recovery=await f.renderTarget(invoicesPath,{after});
    assert.match(recovery,/Issued invoice list could not be verified/);
    assert.match(recovery,/No invoices were shown/);
    assert.doesNotMatch(recovery,/invalid family list|INV-LIST|INV-SYNTHETIC|Synthetic student|KWD 1\.234|Next page|View invoice|No issued invoices/);
    const retry=navigation(recovery,'Reload this invoice page');
    expectNavigation(retry,invoicesPath,{after});
    const expected=[{path:memberApi,query:{}},{path:invoicesApi,query:{limit:'25',after}}];
    assert.deepEqual(f.calls,expected);
    const verified=await f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams));
    assert.match(verified,/INV-LIST-RECOVERED/);
    assert.doesNotMatch(verified,/Issued invoice list could not be verified|No issued invoices/);
    expectNavigation(navigation(verified,'View invoice'),invoicesPath+'/'+verifiedRow.id,{invoiceAfter:after});
    assert.deepEqual(f.calls,[...expected,...expected]);
  }
});

test('a guardian comparing installments can return from the issued invoice to the same receipt page',async()=>{
  const invoiceAfter=id(0), after=id(10);
  const f=fixture({recordedMinor:25,payments:[receipt(11,25)]});
  const visit=(target:URL)=>f.renderTarget(target.pathname,Object.fromEntries(target.searchParams));
  const ledger=await f.renderTarget(receiptsPath,{invoiceAfter,after});
  const back=navigation(ledger,'Back to invoice '+invoice.reference);
  expectNavigation(back,invoicePath,{invoiceAfter,receiptAfter:after});
  const detail=await visit(back);
  assert.match(detail,/Synthetic fee/);
  assert.doesNotMatch(detail,/RCPT-|Receipt history/);
  expectNavigation(navigation(detail,'My invoices'),invoicesPath,{after:invoiceAfter});
  const reopen=navigation(detail,'View recorded fee receipts');
  expectNavigation(reopen,receiptsPath,{invoiceAfter,after});
  assert.match(await visit(reopen),new RegExp(receipt(11,25).receiptReference));
  assert.deepEqual(f.calls,[
    {path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25',after}},
    {path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25',after}},
  ]);

  f.unlink();
  await assert.rejects(visit(back),denied);
  await assert.rejects(visit(reopen),denied);
  assert.deepEqual(f.calls.slice(-4),[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:memberApi,query:{}},{path:invoiceApi,query:{}}]);
});

for(const status of [503,206]) test('a temporary '+status+' invoice retry preserves the original later receipt page without a side read',async()=>{
  const invoiceAfter=id(0),after=id(10),exactInvoiceReplies:Response[]=[];
  const f=fixture({recordedMinor:25,payments:[receipt(11,25)],exactInvoiceReplies});
  const visit=(target:URL)=>f.renderTarget(target.pathname,Object.fromEntries(target.searchParams));
  const invoiceReads=[{path:memberApi,query:{}},{path:invoiceApi,query:{}}];
  const receiptReads=[...invoiceReads,{path:receiptApi,query:{limit:'25',after}}];
  const ledger=await f.renderTarget(receiptsPath,{invoiceAfter,after});
  const back=navigation(ledger,'Back to invoice '+invoice.reference);
  expectNavigation(back,invoicePath,{invoiceAfter,receiptAfter:after});
  assert.deepEqual(f.calls.splice(0),receiptReads);

  exactInvoiceReplies.push(status===206
    ? Response.json({invoice,lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]},{status})
    : new Response('Synthetic unavailable',{status}));
  const unavailable=await visit(back);
  assert.match(unavailable,/Invoice details are temporarily unavailable/);
  assert.doesNotMatch(unavailable,/INV-SYNTHETIC|Synthetic student|Synthetic fee|Receipt history|Invoice balance|View recorded fee receipts/);
  assert.deepEqual(f.calls.splice(0),invoiceReads);
  const retry=navigation(unavailable,'Retry this invoice');
  expectNavigation(retry,invoicePath,{invoiceAfter,receiptAfter:after});

  const detail=await visit(retry);
  assert.match(detail,/Synthetic fee/);
  const reopen=navigation(detail,'View recorded fee receipts');
  expectNavigation(reopen,receiptsPath,{invoiceAfter,after});
  assert.deepEqual(f.calls.splice(0),invoiceReads);
  assert.match(await visit(reopen),new RegExp(receipt(11,25).receiptReference));
  assert.deepEqual(f.calls.splice(0),receiptReads);

  f.unlink();
  await assert.rejects(visit(retry),denied);
  await assert.rejects(visit(reopen),denied);
  assert.deepEqual(f.calls,[...invoiceReads,...invoiceReads]);
});

test('an unusable optional receipt return hint keeps the authorized invoice and first receipt page',async()=>{
  const f=fixture({recordedMinor:0,payments:[]});
  const invoiceAfter=id(0);
  for(const receiptAfter of ['//example.test','',id(10).toUpperCase(),[id(10),id(10)]]){
    f.failNextInvoice(503);
    const unavailable=await f.renderTarget(invoicePath,{invoiceAfter,receiptAfter});
    const retry=navigation(unavailable,'Retry this invoice');
    expectNavigation(retry,invoicePath,{invoiceAfter});
    const detail=await f.renderTarget(retry.pathname,Object.fromEntries(retry.searchParams));
    assert.match(detail,/Synthetic fee/);
    expectNavigation(navigation(detail,'View recorded fee receipts'),receiptsPath,{invoiceAfter});
    assert.deepEqual(f.calls.splice(0),[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
      {path:memberApi,query:{}},{path:invoiceApi,query:{}}]);
  }
});

test('guardian exact receipt needs the same complete issued invoice on both sides of the point read',async()=>{
  const row=receipt(11,500), point={reference:row.receiptReference,after:id(9),invoiceAfter:id(4)};
  const route=receiptsPath+'/check';
  const predecessor=id(10);
  const exactCalls=[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:receiptApi,query:{limit:'1',after:predecessor}},{path:invoiceApi,query:{}}];
  const detail=(status=200,headers:Record<string,string>={},reference=invoice.reference)=>Response.json(
    {invoice:{...invoice,reference},lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]},
    {status,headers},
  );
  const f=fixture({recordedMinor:500,payments:[row],exactInvoiceReplies:[
    detail(206),
    detail(),detail(200,{'Content-Range':'bytes 0-20/200'}),
    detail(),detail(200,{},'INV-SYNTHETIC-DIFFERENT'),
    detail(),detail(),
  ]});
  const hidden=new RegExp(row.receiptReference+'|'+invoice.reference+'|KWD 0\\.500');
  for (const calls of [exactCalls.slice(0,2),exactCalls,exactCalls]) {
    const unavailable=await f.renderTarget(route,point);
    assert.match(unavailable,/Receipt status unavailable/);
    assert.doesNotMatch(unavailable.replace(/href="[^"]*"/gu,''),hidden);
    expectNavigation(navigation(unavailable,'Check again'),route,point);
    assert.deepEqual(f.calls.splice(0),calls);
  }
  const current=await f.renderTarget(route,point);
  assert.match(current,new RegExp(row.receiptReference));
  assert.match(current,/KWD 0\.500/);
  expectNavigation(navigation(current,'Back to receipt history'),receiptsPath,{after:point.after,invoiceAfter:point.invoiceAfter});
  assert.deepEqual(f.calls,exactCalls);
});

test('guardian exact receipt rejects mixed media and retries the same selection without displaying a receipt',async()=>{
  const row=receipt(11,500), query={reference:row.receiptReference,after:id(9),invoiceAfter:id(4)};
  const route=receiptsPath+'/check';
  const issue=(type:string)=>Response.json({
    balance:{currency:'KWD',currencyMinorDigits:3,invoiceMinor:1234,recordedMinor:500,remainingMinor:734},
    payments:[row],
  },{headers:{'Content-Type':type,'Cache-Control':'no-store'}});
  const f=fixture({recordedMinor:500,payments:[row],receiptReplies:[
    issue('application/json; charset=utf-8, text/plain'),issue('Application/JSON; Charset=UTF-8'),
  ]});
  const exactCalls=[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
    {path:receiptApi,query:{limit:'1',after:id(10)}}];
  const neutral=await f.renderTarget(route,query);
  assert.match(neutral,/Receipt status unavailable/);
  assert.ok(!neutral.replace(/href="[^"]*"/gu,'').includes(row.receiptReference));
  assert.doesNotMatch(neutral,/KWD 0\.500|Open print view/);
  expectNavigation(navigation(neutral,'Check again'),route,query);
  assert.deepEqual(f.calls.splice(0),exactCalls);

  const checked=await f.renderTarget(route,query);
  assert.match(checked,new RegExp(row.receiptReference));
  assert.match(checked,/KWD 0\.500/);
  expectNavigation(navigation(checked,'Open print view for this receipt'),route+'/print',query);
  assert.deepEqual(f.calls,[...exactCalls,{path:invoiceApi,query:{}}]);
});

test('guardian invoice denial after its exact receipt point read never renders the receipt',async()=>{
  const row=receipt(11,500);
  for (const status of [401,403,404]) {
    const f=fixture({recordedMinor:500,payments:[row],exactInvoiceReplies:[
      Response.json({invoice,lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]}),
      new Response(null,{status}),
    ]});
    await assert.rejects(f.renderTarget(receiptsPath+'/check',{reference:row.receiptReference}),denied);
    assert.deepEqual(f.calls.map((call)=>call.path),[memberApi,invoiceApi,receiptApi,invoiceApi]);
  }
});

test('receipt history requires a complete exact invoice before reading the selected receipt page',async()=>{
  const balance={currency:'KWD',currencyMinorDigits:3,invoiceMinor:1234,recordedMinor:500,remainingMinor:734};
  const data={invoice,lines:[{label:'Synthetic fee',dueOn:'2026-12-01',amountMinor:1234}]};
  const context={invoiceAfter:id(6),after:id(10)};
  const incomplete:ResponseInit[]=[
    {status:206},
    {status:200,headers:{'Content-Range':'items 0-0/2'}},
    {status:200,headers:{'Content-Type':'text/plain'}},
  ];
  for(const init of incomplete){
    const f=fixture({recordedMinor:500,payments:[receipt(11,500)],exactInvoiceReplies:[Response.json(data,init)],
      receiptReplies:[Response.json({balance,payments:[receipt(11,500)]})]});
    const html=await f.renderTarget(receiptsPath,context);
    assert.match(html,/The invoice could not be checked/);
    assert.match(html,new RegExp(receiptsPath+'\\?'+new URLSearchParams(context).toString().replace('&','&amp;')));
    assert.doesNotMatch(html,/Invoice balance|Receipt history|INV-SYNTHETIC|KWD 0\.734|Next receipt page/);
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}}]);
    const current=await f.renderTarget(receiptsPath,context);
    assert.match(current,/Invoice balance/);
    assert.match(current,/KWD 0\.734/);
    assert.deepEqual(f.calls.slice(2),[{path:memberApi,query:{}},{path:invoiceApi,query:{}},
      {path:receiptApi,query:{limit:'25',after:id(10)}}]);
  }
});

test('a valid-looking but incomplete receipt history never presents balances, references or lookahead',async()=>{
  const balance={currency:'KWD',currencyMinorDigits:3,invoiceMinor:1234,recordedMinor:25,remainingMinor:1209};
  const payments=Array.from({length:25},(_,i)=>receipt(i+11,1));
  const context={invoiceAfter:id(6),after:id(10)};
  const calls=[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25',after:id(10)}}];
  const incomplete:ResponseInit[]=[
    {status:206},
    {status:200,headers:{'Content-Range':'items 0-24/26'}},
    {status:200,headers:{'Content-Type':'text/plain'}},
  ];
  for(const init of incomplete){
    const f=fixture({recordedMinor:25,payments,receiptReplies:[Response.json({balance,payments},init)]});
    const html=await f.renderTarget(receiptsPath,context);
    assert.match(html,/Receipts are temporarily unavailable/);
    assert.match(html,new RegExp(receiptsPath+'\\?'+new URLSearchParams(context).toString().replace('&','&amp;')));
    assert.doesNotMatch(html,/Invoice balance|Receipt history|RCPT-|KWD 1\.209|Next receipt page/);
    assert.deepEqual(f.calls,calls);
    const current=await f.renderTarget(receiptsPath,context);
    assert.match(current,/Invoice balance/);
    assert.match(current,/KWD 1\.209/);
    assert.match(current,/Next receipt page/);
    assert.deepEqual(f.calls,[...calls,...calls]);
  }
});

test('receipt history keeps hard ledger denials in the normal denial path, not retry UI',async()=>{
  for(const status of [401,403,404]){
    const f=fixture({recordedMinor:0,payments:[],receiptReplies:[new Response(null,{status})]});
    await assert.rejects(()=>f.render(),error=>error===denied);
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25'}}]);
  }
});

test('mixed successful response media cannot confirm a guardian receipt history is empty',async()=>{
  const query={invoiceAfter:id(6),after:id(10)};
  const calls=[{path:memberApi,query:{}},{path:invoiceApi,query:{}},{path:receiptApi,query:{limit:'25',after:id(10)}}];
  const data={balance:{currency:'KWD',currencyMinorDigits:3,invoiceMinor:1234,recordedMinor:0,remainingMinor:1234},payments:[]};
  let cancelled=false;
  const response=new Response(new ReadableStream({
    start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(data)));},
    pull(controller){controller.close();},
    cancel(){cancelled=true;},
  }),{headers:{'Content-Type':'application/json; charset=utf-8, text/plain','Cache-Control':'no-store'}});
  const f=fixture({recordedMinor:0,payments:[],receiptReplies:[response,
    Response.json(data,{headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'}})]});
  const unavailable=await f.renderTarget(receiptsPath,query);
  assert.match(unavailable,/Receipts are temporarily unavailable/);
  assert.doesNotMatch(unavailable,/Invoice balance|Receipt history|No more receipts|KWD|Next receipt page/);
  assert.equal(cancelled,true);
  assert.deepEqual(f.calls,calls);
  const retry=navigation(unavailable,'Retry receipt page');
  expectNavigation(retry,receiptsPath,query);
  const recovered=await f.renderTarget(receiptsPath,query);
  assert.match(recovered,/No more receipts on this page/);
  assert.doesNotMatch(recovered,/temporarily unavailable|Retry receipt page|Next receipt page/);
  assert.deepEqual(f.calls,[...calls,...calls]);
});
