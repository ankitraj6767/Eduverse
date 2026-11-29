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
const requireExternal = createRequire(import.meta.url);
const school = {id:'4b015a56-bceb-48ae-bdcd-536e529ee9e6',displayName:'Synthetic school'};
const invoice = {id:'adf94945-9b5c-4614-874e-b7ef754ca903',reference:'INV-SYNTHETIC'};
const exactIssuedAt='2026-03-01T00:15:45+05:30';
const installmentDate='2026-03-01';
const after = '24d52735-497f-468f-8065-1bd0d08924ba';
const alert = 'This may include installments that are not yet due. Check the dates on the issued invoice.';

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number) { super('fixture API error'); this.status=status; }
}

type Errors = { invoiceDetail?:boolean; invoiceStatus?:number; receiptStatus?:number; invalidLedger?:boolean; invoiceAfter?:string; calls?:string[] };

async function renderFixture(remainingMinor: number, cursor?: string, errors:Errors={}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls = errors.calls ?? [];
  const session = 'synthetic-guardian';
  const paths = {
    api:resolve(web,'lib/api'),
    auth:resolve(web,'lib/auth'),
    invoice:resolve(web,'lib/fee-invoices'),
    receipts:resolve(web,'lib/family-receipts'),
    runtime:resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'),
  };
  // Evaluate the actual server route, frame, cursor parser and currency
  // formatter. Substitute Next bindings and the already-authorized responses.
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(file,'utf8'), {
      fileName:file, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    modules.set(file,module.exports);
    const imports = (name:string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound:() => {throw new Error('fixture:notFound');},
        redirect:(path:string) => {throw new Error('fixture:redirect:' + path);},
      };
      if (name === 'next/link') return ({children,href,className}: {children?:ReactNode;href:string;className?:string}) =>
        createElement('a',{href,className},children);
      if (name.endsWith('.module.css')) return {totals:'totals',list:'list',receipt:'receipt'};
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file),name);
      if (path === paths.auth) return {sessionToken:async () => session};
      if (path === paths.api) return {
        ApiError:FixtureApiError,
        memberships:async (token:string) => {assert.equal(token,session); calls.push('school'); return [school];},
        response:async (path:string, token:string, body?:unknown, method='GET') => {
          assert.ok(errors.invoiceDetail);
          assert.deepEqual([path,token,body,method],['/api/v1/schools/'+school.id+'/my-fee-invoices/'+invoice.id,session,undefined,'GET']);
          calls.push('invoice');
          if(errors.invoiceStatus)throw new FixtureApiError(errors.invoiceStatus);
          return Response.json({invoice:{...invoice,studentName:'Synthetic learner',issuedAt:exactIssuedAt,
            totalMinor:1234,currencyMinorDigits:3,currency:'KWD'},
            lines:[{label:'Spring installment',dueOn:installmentDate,amountMinor:1234}]});
        },
      };
      if (path === paths.invoice && !errors.invoiceDetail) return {
        familyInvoice:async (token:string,schoolId:string,invoiceId:string) => {
          assert.deepEqual([token,schoolId,invoiceId],[session,school.id,invoice.id]);
          calls.push('invoice');
          if (errors.invoiceStatus) throw new FixtureApiError(errors.invoiceStatus);
          return {invoice};
        },
      };
      if (path === paths.receipts) return {
        familyReceipts:async (token:string,schoolId:string,issuedInvoice:unknown,cursorInput:unknown) => {
          assert.deepEqual([token,schoolId,issuedInvoice,cursorInput],[session,school.id,invoice,cursor]);
          calls.push('receipts');
          if (errors.receiptStatus) throw new FixtureApiError(errors.receiptStatus);
          if (errors.invalidLedger) throw new Error('fixture inconsistent ledger');
          return {balance:{invoiceMinor:1234, recordedMinor:1234-remainingMinor, remainingMinor, currencyMinorDigits:3, currency:'KWD'},
            payments:[{id:'98193d07-c52f-4a68-bf32-000000000002',receiptReference:'RCPT-98193D07C52F4A68BF32000000000002',
              method:'CHEQUE',receivedOn:'2026-02-28',amountMinor:480,reversed:true}]};
        },
      };
      if (path === paths.runtime) return {RevalidatePrivatePage:() => null};
      return load([path,path + '.ts',path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText,['require','module','exports'],{filename:file})(imports,module,module.exports);
    return module.exports;
  }

  type Props = {params:Promise<{schoolId:string;invoiceId:string}>;searchParams:Promise<{after?:string;invoiceAfter?:string}>};
  const route = load(resolve(web,'app/workspace/[schoolId]/my-invoices/[invoiceId]',errors.invoiceDetail?'page.tsx':'receipts/page.tsx')) as {
    default:(props:Props)=>Promise<ReactNode>;
  };
  const html = renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),
    searchParams:Promise.resolve({after:cursor,invoiceAfter:errors.invoiceAfter})}));
  assert.deepEqual(calls,errors.invoiceDetail?['school','invoice']:['school','invoice','receipts']);
  return html;
}

test('a positive remainder names the entire invoice and cautions that installments may not be due', async () => {
  const html = await renderFixture(754,after);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 0\.754<\/dd>/);
  assert.equal(html.split(alert).length - 1,1);
  assert.doesNotMatch(html,/<dt>Remaining balance<\/dt>|<dt>Amount due/);
  assert.match(html,/KWD 1\.234/);
  assert.match(html,/Back to invoice INV-SYNTHETIC/);
  assert.match(html,/First receipt page/);
  assert.match(html,/<time dateTime="2026-02-28">2026-02-28<\/time>/i);
  assert.match(html,/<dd>Reversed<\/dd>/);
  assert.match(html,/It does not collect payments or issue refunds\./);
});

test('a zero remainder retains exact amount and disclaimer, with no installment notice', async () => {
  const html = await renderFixture(0);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 0\.000<\/dd>/);
  assert.ok(!html.includes(alert));
  assert.match(html,/It does not collect payments or issue refunds\./);
  assert.doesNotMatch(html,/First receipt page/);
});

test('a temporarily unavailable receipt ledger offers a read-only retry on the same page and invoice', async () => {
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const detail='/workspace/' + school.id + '/my-invoices/' + invoice.id;
  for (const receiptStatus of [502,503,504]) {
    const html=await renderFixture(754,after,{receiptStatus,invoiceAfter});
    assert.match(html,/Receipts are temporarily unavailable/);
    assert.ok(html.includes('href="' + detail + '/receipts?invoiceAfter=' + invoiceAfter + '&amp;after=' + after + '"'));
    assert.ok(html.includes('href="' + detail + '?invoiceAfter=' + invoiceAfter + '"'));
    assert.doesNotMatch(html,/Invoice balance|Receipt history|No receipts|KWD|RCPT-|fixture API error/);
  }
  const restored=await renderFixture(754,after,{invoiceAfter});
  assert.match(restored,/Receipt history/);
  assert.match(restored,/<dd>Reversed<\/dd>/);
});

test('authorization and invalid response failures still fail closed instead of offering ledger retry', async () => {
  for (const [receiptStatus,error] of [[401,/fixture:redirect:\/workspace/],[403,/fixture:notFound/],[404,/fixture:notFound/]] as const) {
    await assert.rejects(renderFixture(0,undefined,{receiptStatus}),error);
  }
  const calls:string[]=[];
  await assert.rejects(renderFixture(0,undefined,{invoiceStatus:503,calls}),FixtureApiError);
  assert.deepEqual(calls,['school','invoice']);
  await assert.rejects(renderFixture(0,undefined,{receiptStatus:500}),FixtureApiError);
  await assert.rejects(renderFixture(0,undefined,{invalidLedger:true}),/fixture inconsistent ledger/);
  const unparsed:string[]=[];
  await assert.rejects(renderFixture(0,'bad-cursor',{calls:unparsed}),/fixture:notFound/);
  assert.deepEqual(unparsed,[]);
});

test('exact issued invoice distinguishes its verified issuance instant from the school installment date',async()=>{
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const html=await renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter});
  assert.match(html,/<strong>Issued at:<\/strong> <time dateTime="2026-03-01T00:15:45\+05:30">28 Feb 2026[^<]*18:45:45 UTC<\/time>/i);
  assert.match(html,/<th scope="col">Due date<\/th>/);
  assert.match(html,/<time dateTime="2026-03-01">2026-03-01<\/time>/i);
  assert.match(html,/INV-SYNTHETIC/);
  assert.match(html,/KWD 1\.234/);
  assert.ok(html.includes('/receipts?invoiceAfter='+invoiceAfter));
  assert.doesNotMatch(html,/Receipt history|Recorded payments|Received on/);
});

test('an exact invoice denial never returns an issuance instant or reads its receipt ledger',async()=>{
  for (const [invoiceStatus,failure] of [[401,/fixture:redirect:\/workspace/],[403,/fixture:notFound/],[404,/fixture:notFound/]] as const) {
    const calls:string[]=[];
    await assert.rejects(renderFixture(0,undefined,{invoiceStatus,invoiceDetail:true,calls}),failure);
    assert.deepEqual(calls,['school','invoice']);
  }
});
