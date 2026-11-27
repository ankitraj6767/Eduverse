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
const after = '24d52735-497f-468f-8065-1bd0d08924ba';
const alert = 'This may include installments that are not yet due. Check the dates on the issued invoice.';

async function renderFixture(remainingMinor: number, cursor?: string) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: string[] = [];
  const session = 'synthetic-guardian';
  const paths = {
    academic:resolve(web,'lib/academic-view'),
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
      if (name === 'next/navigation') return {notFound:() => {throw new Error('Unexpected notFound');}};
      if (name === 'next/link') return ({children,href,className}: {children?:ReactNode;href:string;className?:string}) =>
        createElement('a',{href,className},children);
      if (name.endsWith('.module.css')) return {totals:'totals',list:'list',receipt:'receipt'};
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file),name);
      if (path === paths.academic) return {
        academicView:(value:Promise<unknown>) => value,
        signedSchool:async (id:string) => {assert.equal(id,school.id); calls.push('school'); return {school,token:session};},
      };
      if (path === paths.invoice) return {
        familyInvoice:async (token:string,schoolId:string,invoiceId:string) => {
          assert.deepEqual([token,schoolId,invoiceId],[session,school.id,invoice.id]);
          calls.push('invoice');
          return {invoice};
        },
      };
      if (path === paths.receipts) return {
        familyReceipts:async (token:string,schoolId:string,issuedInvoice:unknown,cursorInput:unknown) => {
          assert.deepEqual([token,schoolId,issuedInvoice,cursorInput],[session,school.id,invoice,cursor]);
          calls.push('receipts');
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

  type Props = {params:Promise<{schoolId:string;invoiceId:string}>;searchParams:Promise<{after?:string}>};
  const route = load(resolve(web,'app/workspace/[schoolId]/my-invoices/[invoiceId]/receipts/page.tsx')) as {
    default:(props:Props)=>Promise<ReactNode>;
  };
  const html = renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),
    searchParams:Promise.resolve({after:cursor})}));
  assert.deepEqual(calls,['school','invoice','receipts']);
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
