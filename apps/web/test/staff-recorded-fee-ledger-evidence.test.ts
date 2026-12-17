import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as shared from '../lib/contracts.ts';
import * as fees from '../lib/fee-plan-contracts.ts';
import * as invoices from '../lib/fee-invoice-contracts.ts';
import * as integrity from '../lib/invoice-integrity-contracts.ts';
import * as ledger from '../lib/recorded-fee-payment-contracts.ts';

const web = fileURLToPath(new URL('../',import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '98193d07-c52f-4a68-bf32-' + n.toString(16).padStart(12, '0');
const schoolId = id(100), invoiceId = id(101), session = 'synthetic-fees-staff';
const invoice = {id:invoiceId,reference:'INV-SYNTHETIC',currency:'KWD',currencyMinorDigits:3,
  planId:id(102),studentId:id(103),createdAt:'2026-11-25T10:00:00Z',revision:1};
const invoicePath = '/workspace/' + schoolId + '/fees/invoices/' + invoiceId;
const invoiceApi = '/api/v1/schools/' + schoolId + '/fee-invoices/' + invoiceId;
const apiPath = invoiceApi + '/recorded-payments?limit=21';
const readOnly = [fees.FEES_READ];
const grants = [...readOnly, ledger.RECORD_FEE_PAYMENT, ledger.REVERSE_FEE_PAYMENT];
const routeDirectory = 'app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments';
const unreconciled = 'The receipt page and invoice balance could not be reconciled.';
const balance = (recordedMinor: number) => ({
  invoiceMinor: 1234, recordedMinor, remainingMinor: 1234 - recordedMinor, currency:'KWD', currencyMinorDigits:3,
});
const row = (n: number, amountMinor: number, reversed = false) => ({
  id:id(n),receiptReference:'RCPT-'+id(n).replaceAll('-','').toUpperCase(),amountMinor,reversed,method:'CASH',
  receivedOn:'2026-11-27',createdAt:'2026-11-27T12:00:00Z',reversedAt:reversed?'2026-11-28T12:00:00Z':null,
});

async function fixture(recordedMinor: number, payments: Array<ReturnType<typeof row>>, after?: string, permissions=grants,
    options:{ledgerStatus?:number,invoiceStatus?:number,invoiceState?:'ISSUED'|'DRAFT',routeSchool?:string,invoiceMismatch?:boolean,
      invalidLedger?:boolean,omitLedgerNoStore?:boolean,omitLedgerMedia?:boolean,ledgerEnvelope?:ResponseInit,ledgerError?:Error,invoiceError?:Error}={}) {
  const cache = new Map<string, object>(), calls: string[] = [];
  const fixtureFetch:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,'https://fees-fixture.invalid');
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+session);
    if(input.pathname==='/api/v1/me/schools'){
      calls.push('school');
      return Response.json([{id:schoolId,displayName:'Synthetic school',slug:'synthetic-school',permissions}]);
    }
    if(input.pathname===invoiceApi){
      calls.push('invoice');
      if(options.invoiceError)throw options.invoiceError;
      if(options.invoiceStatus)return new Response(null,{status:options.invoiceStatus});
      const state=options.invoiceState??'ISSUED';
      return Response.json({invoice:{...invoice,state,id:options.invoiceMismatch?id(109):invoice.id,
        issuedAt:state==='ISSUED'?'2026-11-26T10:00:00Z':null},
      totalMinor:1234,lines:[{label:'Synthetic fee line',amountMinor:1234,dueOn:'2026-11-30'}]});
    }
    const suffix = after ? '&after=' + after : '';
    assert.equal(input.pathname+input.search,apiPath+suffix);
    calls.push('ledger');
    if(options.ledgerError)throw options.ledgerError;
    if(options.ledgerStatus)return new Response(null,{status:options.ledgerStatus});
    const headers=new Headers(options.ledgerEnvelope?.headers);
    if (!options.omitLedgerNoStore && !headers.has('Cache-Control')) headers.set('Cache-Control','no-store');
    const body=options.invalidLedger ? {balance:'not a ledger'} : {balance:balance(recordedMinor),payments};
    const envelope={...options.ledgerEnvelope,headers};
    return options.omitLedgerMedia ? new Response(new TextEncoder().encode(JSON.stringify(body)),envelope) :
      Response.json(body,envelope);
  };
  function load(file: string) {
    const cached = cache.get(file);
    if (cached) return cached;
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(file,'utf8'), {
      fileName:file, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true},
    });
    assert.deepEqual(diagnostics,[]);
    const exports = {};
    cache.set(file,exports);
    const imports = (name:string): unknown => {
      if(name==='server-only')return {};
      if(name==='next/navigation')return {
        notFound:()=>{throw new Error('Synthetic not found');},
        redirect:(path:string)=>{throw new Error('Synthetic redirect: '+path);},
      };
      if(name==='next/link')return ({href,children}: {href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('/auth'))return {sessionToken:async()=>session};
      if(name.endsWith('/invoice-integrity-contracts'))return integrity;
      if(name.endsWith('/recorded-fee-payment-contracts'))return ledger;
      if(name.endsWith('/fee-plan-contracts'))return fees;
      if(name.endsWith('/fee-invoice-contracts'))return invoices;
      if(name.endsWith('/contracts'))return shared;
      if(name.endsWith('/frame'))return {FeeFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./record-form'||name==='./reverse-form')return {
        RecordFeeForm:()=>createElement('button',null,'Fixture record'),ReverseFeeForm:()=>createElement('button',null,'Fixture reverse'),
      };
      if(name.startsWith('.'))return load(resolve(dirname(file),name.endsWith('.ts')?name:name+'.ts'));
      return external(name);
    };
    compileFunction(outputText,['require','exports','fetch','process'],{filename:file})(
      imports,exports,fixtureFetch,{env:{EDUVERSE_API_ORIGIN:'https://fees-fixture.invalid'}});
    return exports;
  }
  const route = load(resolve(web,routeDirectory,'page.tsx')) as typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/page.tsx');
  const render = async () => renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:options.routeSchool??schoolId,invoiceId}),
    searchParams:Promise.resolve({after})}));
  return {render,calls};
}

test('a contradictory receipt page cannot display receipts or controls and links to exact independent invoice integrity',async()=>{
  for(const [total,rows,cursor] of [
    [60,[row(1,40)],undefined], [40,[row(1,60)],undefined], [0,[row(1,1235,true)],undefined],
    [80,[row(1,40),row(1,40)],undefined], [80,[row(2,40),row(1,40)],undefined],
    [80,[row(1,40)],id(1)],
  ] as const){
    const f=await fixture(total,[...rows],cursor);
    const html=await f.render();
    assert.ok(html.includes(unreconciled));
    assert.match(html,/role="alert"/);
    assert.doesNotMatch(html,/RCPT-|KWD |Invoice balance|Fixture record|Fixture reverse/);
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(cursor??'first')+'"'));
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments'+(cursor?'?after='+cursor:'')+'"'));
    assert.deepEqual(f.calls,['school','invoice','ledger']);
  }
});

test('a well-formed reference for a different receipt never labels a staff row or exposes ledger actions',async()=>{
  const wrongReference=row(9,40).receiptReference;
  for(const reversed of [false,true]){
    const f=await fixture(reversed?0:40,[{...row(1,40,reversed),receiptReference:wrongReference}]);
    const html=await f.render();
    assert.ok(html.includes(unreconciled));
    assert.match(html,/role="alert"/);
    assert.doesNotMatch(html,/RCPT-|KWD |Invoice balance|Fixture record|Fixture reverse/);
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+('first')+'"'));
    assert.deepEqual(f.calls,['school','invoice','ledger']);
  }
});

test('complete authorized offline receipts reconcile active amounts only and preserve the existing action grants',async()=>{
  const payments=[row(1,40),row(2,50,true)];
  const editor=await fixture(40,payments);
  const html=await editor.render();
  assert.match(html,/<dt>Currently recorded<\/dt><dd>KWD 0\.040<\/dd>/);
  assert.ok(html.includes(payments[1].receiptReference));
  assert.match(html,/Reversed in the ledger\. No refund sent\./);
  assert.match(html,/Fixture record/);
  assert.equal(html.split('Fixture reverse').length-1,1);
  const viewer=await fixture(40,payments,undefined,readOnly);
  const preview=await viewer.render();
  assert.ok(preview.includes(payments[0].receiptReference));
  assert.doesNotMatch(preview,/Fixture record|Fixture reverse/);
  const denied=await fixture(40,payments,undefined,[ledger.RECORD_FEE_PAYMENT,ledger.REVERSE_FEE_PAYMENT]);
  await assert.rejects(denied.render(),/Synthetic not found/);
  assert.deepEqual(denied.calls,['school']);
});

test('page two shows the exact recorded reversal instant separately from the original received date',async()=>{
  const cursor=id(9);
  const reversed={...row(10,40,true),reversedAt:'2026-11-28T15:45:30.123456+05:30'};
  const f=await fixture(40,[reversed],cursor,readOnly);
  const html=await f.render();
  assert.ok(html.includes(reversed.receiptReference));
  assert.match(html,/Received <time dateTime="2026-11-27">2026-11-27<\/time>/);
  assert.match(html,/Reversal recorded <time dateTime="2026-11-28T15:45:30\.123456\+05:30">2026-11-28 10:15:30\.123 UTC<\/time>/);
  assert.match(html,/Reversed in the ledger\. No refund sent\./);
  assert.match(html,/First receipt page/);
  assert.doesNotMatch(html,/Fixture reverse|Fixture record/);
  assert.deepEqual(f.calls,['school','invoice','ledger']);
  const active=await fixture(40,[row(10,40)],cursor);
  const activeHtml=await active.render();
  assert.doesNotMatch(activeHtml,/Reversal recorded|No refund sent/);
  assert.match(activeHtml,/Fixture reverse/);
});

test('partial receipt pages preserve original navigation and count invisible lookahead only when validating',async()=>{
  const full=Array.from({length:21},(_,i)=>row(i+1,1));
  const valid=await fixture(22,full);
  const html=await valid.render();
  assert.ok(html.includes(full[19].receiptReference));
  assert.ok(!html.includes(full[20].receiptReference));
  assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+id(20)+'"'));
  const lookahead=await fixture(20,full);
  assert.ok((await lookahead.render()).includes(unreconciled));
  const cursor=id(10).toUpperCase();
  const incomplete=await fixture(22,[row(11,1)],cursor);
  const later=await incomplete.render();
  assert.ok(later.includes('First receipt page'));
  assert.ok(later.includes(row(11,1).receiptReference));
  const cursorInPayload=await fixture(22,[row(10,1)],cursor);
  assert.ok((await cursorInPayload.render()).includes(unreconciled));
  const emptyLater=await fixture(22,[],id(20));
  assert.match(await emptyLater.render(),/No recorded receipts on this page/);
});


test('an exact issued ledger upstream 5xx preserves neutral same-invoice read-only recovery and no money or actions',async()=>{
  for(const [status,after,permissions] of [
    [502,undefined,grants],[503,id(3),readOnly],[504,id(4),grants],
  ] as const){
    const f=await fixture(40,[row(1,40)],after,[...permissions],{ledgerStatus:status});
    const html=await f.render();
    assert.match(html,/Recorded receipts could not be loaded right now/);
    assert.match(html,/role="alert"/);
    assert.doesNotMatch(html,/RCPT-|KWD |Currently recorded|Fixture record|Fixture reverse|No recorded receipts/);
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(after??'first')+'"'));
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments'+(after?'?after='+after:'')+'"'));
    assert.deepEqual(f.calls,['school','invoice','ledger']);
  }
});

test('wrong tenant, missing read role, unissued/mismatched invoice and explicit ledger denial never become outage recovery',async()=>{
  for(const [permissions,options,expected,calls] of [
    [readOnly,{routeSchool:id(104)},/Synthetic not found/,['school']],
    [[ledger.RECORD_FEE_PAYMENT],{},/Synthetic not found/,['school']],
    [readOnly,{invoiceState:'DRAFT'},/Synthetic not found/,['school','invoice']],
    [readOnly,{invoiceMismatch:true},/Unexpected invoice record/,['school','invoice']],
    [readOnly,{invoiceStatus:503},/Eduverse API request failed/,['school','invoice']],
    [readOnly,{ledgerStatus:401},/Synthetic redirect: \/workspace/,['school','invoice','ledger']],
    [readOnly,{ledgerStatus:403},/Synthetic not found/,['school','invoice','ledger']],
    [readOnly,{ledgerStatus:404},/Synthetic not found/,['school','invoice','ledger']],
    [readOnly,{ledgerStatus:429},/Eduverse API request failed/,['school','invoice','ledger']],
    [readOnly,{invalidLedger:true},/Invalid input/,['school','invoice','ledger']],
  ] as const){
    const f=await fixture(40,[],undefined,[...permissions],options);
    await assert.rejects(f.render(),expected);
    assert.deepEqual(f.calls,calls);
  }
});

test('an incomplete HTTP receipt page never exposes amounts, records or actions and keeps the exact refresh cursor',async()=>{
  const cursor=id(3);
  for(const [after,body,recorded] of [
    [undefined,[row(4,40)],40],[cursor,[],40],[cursor,[row(4,40)],40],
  ] as const){
    for(const ledgerEnvelope of [
      {status:202},{status:206},{status:206,headers:{'Content-Range':'items 0-0/2'}},
      {status:200,headers:{'Content-Range':'items 0-0/2'}},
    ] satisfies ResponseInit[]){
      const f=await fixture(recorded,[...body],after,grants,{ledgerEnvelope});
      const html=await f.render();
      assert.match(html,/Recorded receipts could not be loaded right now/);
      assert.match(html,/role="alert"/);
      assert.doesNotMatch(html,/RCPT-|KWD |Currently recorded|Fixture record|Fixture reverse|No recorded receipts|Next receipt page/);
      assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(after??'first')+'"'));
      assert.ok(html.includes('href="'+invoicePath+'/recorded-payments'+(after?'?after='+after:'')+'">Refresh ledger'));
      assert.deepEqual(f.calls,['school','invoice','ledger']);
    }
  }
  const restored=await fixture(40,[row(4,40)],cursor);
  const html=await restored.render();
  assert.match(html,/Fixture reverse/);
  assert.ok(html.includes(row(4,40).receiptReference));
  assert.deepEqual(restored.calls,['school','invoice','ledger']);
});

test('a lost staff ledger read leaves the exact issued invoice and cursor retryable without showing any receipt or action',async()=>{
  const after=id(10),receipt=row(11,40);
  const failures=[
    new DOMException('Synthetic fetch deadline','TimeoutError'),
    new DOMException('Synthetic request interrupted','AbortError'),
    new TypeError('fetch failed',{cause:new Error('Synthetic network loss')}),
  ];
  for(const ledgerError of failures){
    const f=await fixture(40,[receipt],after,grants,{ledgerError});
    const html=await f.render();
    assert.match(html,/Recorded receipts could not be loaded right now/);
    assert.doesNotMatch(html,/RCPT-|KWD |Currently recorded|Fixture record|Fixture reverse|No recorded receipts|Next receipt page/);
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(after)+'"'));
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+after+'">Refresh ledger'));
    assert.deepEqual(f.calls,['school','invoice','ledger']);
  }
  const recovered=await fixture(40,[receipt],after,grants);
  assert.ok((await recovered.render()).includes(receipt.receiptReference));
  assert.deepEqual(recovered.calls,['school','invoice','ledger']);
});

test('only typed transport loss after verifying the issued invoice is eligible for staff ledger recovery',async()=>{
  const invoiceError=new DOMException('Synthetic invoice timeout','TimeoutError');
  const invoice=await fixture(0,[],undefined,readOnly,{invoiceError});
  await assert.rejects(invoice.render(),{name:'TimeoutError',message:invoiceError.message});
  assert.deepEqual(invoice.calls,['school','invoice']);
  const ledgerError=new TypeError('Synthetic unexpected application type error');
  const ledger=await fixture(0,[],undefined,readOnly,{ledgerError});
  await assert.rejects(ledger.render(),{name:'TypeError',message:ledgerError.message});
  assert.deepEqual(ledger.calls,['school','invoice','ledger']);
});


test('a shape-valid non-JSON ledger response cannot confirm amounts, reversals or actions',async()=>{
  const cursor=id(10),receipt=row(11,40,true);
  for(const options of [
    {omitLedgerMedia:true},
    {ledgerEnvelope:{headers:{'Content-Type':'text/plain'}}},
    {ledgerEnvelope:{headers:{'Content-Type':'application/problem+json'}}},
    {ledgerEnvelope:{headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}}},
  ]){
    const f=await fixture(0,[receipt],cursor,grants,options);
    const html=await f.render();
    assert.match(html,/Recorded receipts could not be loaded right now/);
    assert.doesNotMatch(html,/RCPT-|KWD |Currently recorded|Reversal recorded|No refund sent|Fixture record|Fixture reverse|No recorded receipts/);
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(cursor)+'"'));
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+cursor+'">Refresh ledger'));
    assert.deepEqual(f.calls,['school','invoice','ledger']);
  }
});

test('a cacheable or missing-no-store ledger response cannot confirm either presence or absence',async()=>{
  const cursor=id(10),receipt=row(11,40);
  for(const options of [
    {omitLedgerNoStore:true},
    {ledgerEnvelope:{headers:{'Cache-Control':'public, max-age=60'}}},
    {ledgerEnvelope:{headers:{'Cache-Control':'private, no-cache, max-age=0'}}},
    {ledgerEnvelope:{headers:{'Cache-Control':'x-no-store'}}},
    {ledgerEnvelope:{headers:{'Cache-Control':'test-extension="a, no-store, b", max-age=60'}}},
    {ledgerEnvelope:{headers:{'Cache-Control':'private, no-store="yes"'}}},
  ]){
    for(const [amount,payments] of [[0,[]],[40,[receipt]]] as const){
      const f=await fixture(amount,[...payments],cursor,grants,options);
      const html=await f.render();
      assert.match(html,/Recorded receipts could not be loaded right now/);
      assert.doesNotMatch(html,/RCPT-|KWD |Currently recorded|Fixture record|Fixture reverse|No recorded receipts|Next receipt page/);
      assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+(cursor)+'"'));
      assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+cursor+'">Refresh ledger'));
      assert.deepEqual(f.calls,['school','invoice','ledger']);
    }
  }
  const recovered=await fixture(40,[receipt],cursor,grants,{ledgerEnvelope:{headers:{
    'Content-Type':'application/json; charset=utf-8','Cache-Control':'private, test-extension="a, b", NO-STORE',
  }}});
  const html=await recovered.render();
  assert.ok(html.includes(receipt.receiptReference));
  assert.match(html,/Fixture reverse/);
  assert.deepEqual(recovered.calls,['school','invoice','ledger']);
});
