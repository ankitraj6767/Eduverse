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
const invoice = {id:invoiceId,reference:'INV-SYNTHETIC',state:'ISSUED',currency:'KWD',currencyMinorDigits:3};
const invoicePath = '/workspace/' + schoolId + '/fees/invoices/' + invoiceId;
const apiPath = '/api/v1/schools/' + schoolId + '/fee-invoices/' + invoiceId + '/recorded-payments?limit=21';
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

async function fixture(recordedMinor: number, payments: Array<ReturnType<typeof row>>, after?: string, permissions=grants) {
  const cache = new Map<string, object>(), calls: string[] = [];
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
      if(name==='next/navigation')return {notFound:()=>{throw new Error('Synthetic not found');}};
      if(name==='next/link')return ({href,children}: {href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('/academic-view'))return {
        academicView:(value:Promise<unknown>)=>value,
        signedSchool:async (id:string)=>{
          assert.equal(id,schoolId);calls.push('school');
          return {school:{id,displayName:'Synthetic school',permissions},token:session};
        },
      };
      if(name.endsWith('/fee-invoices'))return {staffInvoice:async (...args:unknown[])=>{
        assert.deepEqual(args,[session,schoolId,invoiceId]);calls.push('invoice');return {invoice,totalMinor:1234};
      }};
      if(name.endsWith('/api'))return {response:async (...args:unknown[])=>{
        const suffix = after ? '&after=' + after : '';
        assert.deepEqual(args,[apiPath + suffix,session]);calls.push('ledger');
        return Response.json({balance:balance(recordedMinor),payments});
      }};
      if(name.endsWith('/invoice-integrity-contracts'))return integrity;
      if(name.endsWith('/recorded-fee-payment-contracts'))return ledger;
      if(name.endsWith('/fee-plan-contracts'))return fees;
      if(name.endsWith('/fee-invoice-contracts'))return invoices;
      if(name.endsWith('/contracts'))return shared;
      if(name.endsWith('/frame'))return {FeeFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./record-form'||name==='./reverse-form')return {
        RecordFeeForm:()=>createElement('button',null,'Fixture record'),ReverseFeeForm:()=>createElement('button',null,'Fixture reverse'),
      };
      if(name.startsWith('.'))return load(resolve(dirname(file),name+'.ts'));
      return external(name);
    };
    compileFunction(outputText,['require','exports'],{filename:file})(imports,exports);
    return exports;
  }
  const route = load(resolve(web,routeDirectory,'page.tsx')) as typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/page.tsx');
  const render = async () => renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId,invoiceId}),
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
    assert.ok(html.includes('href="'+invoicePath+'/integrity"'));
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments'+(cursor?'?after='+cursor:'')+'"'));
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
