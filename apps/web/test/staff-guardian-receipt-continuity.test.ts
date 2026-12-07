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

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '688693d7-6f25-475e-8f1c-' + String(n).padStart(12, '0');
const school = { id: id(1), slug: 'synthetic-school', displayName: 'Synthetic school' };
const invoice = { id: id(2), reference: 'SYNTHETIC-ISSUED', currency: 'KWD', currencyMinorDigits: 3,
  issuedAt: '2026-11-28T07:00:00Z', studentName: 'Synthetic student', totalMinor: 1234 };
const lines = [{ label: 'Synthetic tuition', dueOn: '2026-12-01', amountMinor: 1234 }];
const payment = { id: id(6), receiptReference: 'RCPT-' + id(6).replaceAll('-', '').toUpperCase(),
  receivedOn: '2026-11-29', method: 'BANK_TRANSFER', amountMinor: 501, createdAt: '2026-11-29T12:00:00Z' };
const operationId = id(7);
const reversalReason = 'Synthetic internal reversal reason';
const receiptBody = { operationId, method: payment.method, amountMinor: 501, receivedOn: payment.receivedOn };
const membership = '/api/v1/me/schools';
const root = '/api/v1/schools/' + school.id;
const staffInvoice = root + '/fee-invoices/' + invoice.id;
const familyInvoice = root + '/my-fee-invoices/' + invoice.id;
const staffLedger = staffInvoice + '/recorded-payments';
const familyLedger = familyInvoice + '/recorded-payments';
const reversalPath = staffLedger + '/' + payment.id + '/reverse';
const historyRead = familyLedger + '?limit=25';
const exactRead = familyLedger + '?limit=1&after=' + id(5);
const invalidatePath = '/workspace/' + school.id + '/fees/invoices/' + invoice.id + '/recorded-payments';
const origin = 'http://127.0.0.1:8080';
const denied = new Error('Private school resource not found');
const receipter = 'synthetic-receipter';
const reverser = 'synthetic-reverser';
const guardian = 'synthetic-guardian';
const unlinked = 'synthetic-unlinked-guardian';

// This is the Web contract across separate sessions, not native accounting or a payment provider.
// Only the auth boundary, Next primitives, and native HTTP responses are substituted.
test('separate staff actions and guardian pages see one exact offline receipt through replay and reversal', async () => {
  let recorded = false, reversed = false, entries = 0;
  const traces: Array<[string, string, string]> = [];
  const revalidations: string[] = [];
  const reply = (body: unknown, status = 200) => Response.json(body, { status, headers: { 'Cache-Control': 'private, no-store' } });
  const privateReceipt = () => ({ ...payment, reversed, reversedAt: reversed ? '2026-11-30T12:00:00Z' : null });
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    const actor = new Headers(options?.headers).get('Authorization')?.replace(/^Bearer /, '');
    const method = options?.method;
    assert.ok(actor && method);
    const target = url.pathname + url.search;
    traces.push([actor, method, target]);
    if (target === membership) {
      assert.equal(method, 'GET');
      assert.equal(options?.body, undefined);
      return reply([{ ...school, permissions: actor === receipter ? ['fees.read', 'fees.payments.record'] :
        actor === reverser ? ['fees.read', 'fees.payments.reverse'] : [] }]);
    }
    if (target === staffInvoice) {
      assert.ok(actor === receipter || actor === reverser);
      assert.equal(method, 'GET');
      assert.equal(options?.body, undefined);
      return reply({ invoice: { ...invoice, planId: id(3), studentId: id(4), createdAt: invoice.issuedAt,
        revision: 1, state: 'ISSUED' }, lines, totalMinor: invoice.totalMinor });
    }
    if (target === staffLedger) {
      assert.equal(actor, receipter);
      assert.equal(method, 'POST');
      assert.deepEqual(JSON.parse(String(options?.body)), receiptBody);
      if (recorded) return reply(privateReceipt());
      recorded = true;
      ++entries;
      return reply(privateReceipt(), 201);
    }
    if (target === reversalPath) {
      assert.equal(actor, reverser);
      assert.equal(method, 'PUT');
      assert.deepEqual(JSON.parse(String(options?.body)), { reason: reversalReason });
      assert.ok(recorded && !reversed);
      reversed = true;
      ++entries;
      return reply(privateReceipt());
    }
    assert.equal(method, 'GET');
    assert.equal(options?.body, undefined);
    assert.ok(actor === guardian || actor === unlinked);
    if (target === familyInvoice) {
      if (actor === unlinked) return reply(null, 404);
      return reply({ invoice, lines });
    }
    assert.equal(actor, guardian, 'an unlinked guardian never opens the receipt ledger');
    assert.ok(target === historyRead || target === exactRead, target);
    const recordedMinor = recorded && !reversed ? 501 : 0;
    const { id: paymentId, receiptReference, method: paymentMethod, receivedOn, amountMinor } = payment;
    return reply({ balance: { currency: 'KWD', currencyMinorDigits: 3, invoiceMinor: 1234, recordedMinor,
      remainingMinor: 1234 - recordedMinor },
        payments: recorded ? [{ id: paymentId, receiptReference, method: paymentMethod, receivedOn, amountMinor, reversed }] : [] });
  };

  function session(actor: string) {
    const modules = new Map<string, Record<string, unknown>>();
    function load(file: string): Record<string, unknown> {
      const prior = modules.get(file);
      if (prior) return prior;
      const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file,
        reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022,
          jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, ignoreDeprecations: '6.0' } });
      assert.deepEqual(diagnostics, []);
      const module = { exports: {} };
      modules.set(file, module.exports);
      const from = (name: string): unknown => {
        if (name === 'server-only') return {};
        if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw denied; } };
        if (name === 'next/cache') return { revalidatePath: (path: string) => revalidations.push(path) };
        if (name === 'next/link') return ({ children, href, className }: { children?: ReactNode; href: string; className?: string }) =>
          createElement('a', { href, className }, children);
        if (name.endsWith('.module.css')) return {};
        if (!name.startsWith('.')) return external(name);
        const path = resolve(dirname(file), name);
        if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => actor };
        return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
      };
      compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
        from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } },
      );
      return module.exports;
    }
    const schoolRoute = 'app/workspace/[schoolId]/';
    return {
      actions: () => load(resolve(web, schoolRoute + 'fees/invoices/[invoiceId]/recorded-payments/actions.ts')) as
        typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/actions.ts'),
      async render(check = false) {
        const { default: Page } = load(resolve(web, schoolRoute + 'my-invoices/[invoiceId]/receipts/' +
          (check ? 'check/' : '') + 'page.tsx')) as
          typeof import('../app/workspace/[schoolId]/my-invoices/[invoiceId]/receipts/check/page.tsx');
        return renderToStaticMarkup(await Page({ params: Promise.resolve({ schoolId: school.id, invoiceId: invoice.id }),
          searchParams: Promise.resolve(check ? { reference: payment.receiptReference } : {}) }));
      },
    };
  }
  function form(fields: Record<string, string>) {
    const value = new FormData();
    for (const [key, field] of Object.entries(fields)) value.set(key, field);
    return value;
  }
  function consumed(actor: string, operations: string[][]) {
    assert.deepEqual(traces.splice(0), operations.map(([method, path]) => [actor, method, path]));
  }
  const record = session(receipter).actions().recordReceivedPayment;
  const reverse = session(reverser).actions().reverseReceivedPayment;
  const family = session(guardian);
  const recordForm = () => form({ amount: '0.501', method: payment.method, receivedOn: payment.receivedOn, confirmed: 'yes' });
  const reverseForm = () => form({ reason: reversalReason, confirmed: 'yes' });
  const familyReads = [['GET', membership], ['GET', familyInvoice], ['GET', historyRead]];
  const exactReads = [['GET', membership], ['GET', familyInvoice], ['GET', exactRead], ['GET', familyInvoice]];
  const recordReads = [['GET', membership], ['GET', staffInvoice], ['POST', staffLedger]];
  const before = await family.render();
  consumed(guardian, familyReads);
  assert.match(before, /No receipts have been recorded for this invoice/);
  assert.match(before, /Remaining on this invoice<\/dt><dd>KWD 1\.234/);
  assert.ok(!before.includes(payment.receiptReference));

  await assert.rejects(family.actions().recordReceivedPayment(school.id, invoice.id, operationId, recordForm()), denied);
  consumed(guardian, [['GET', membership]]);
  await assert.rejects(session(receipter).actions().reverseReceivedPayment(school.id, invoice.id, payment.id, reverseForm()), denied);
  consumed(receipter, [['GET', membership]]);
  assert.deepEqual(revalidations, []);
  assert.equal(entries, 0);

  assert.deepEqual(await record(school.id, invoice.id, operationId, recordForm()),
    { ok: true, message: 'Recorded as ' + payment.receiptReference + '. No money was moved.' });
  consumed(receipter, recordReads);
  const shown = await family.render();
  consumed(guardian, familyReads);
  assert.equal(entries, 1);
  assert.ok(shown.includes(payment.receiptReference));
  assert.match(shown, /Payment method<\/dt><dd>Bank transfer/);
  assert.match(shown, /2026-11-29/);
  assert.match(shown, /Amount<\/dt><dd>KWD 0\.501/);
  assert.match(shown, /Payments counted toward this balance<\/dt><dd>KWD 0\.501/);
  assert.match(shown, /Remaining on this invoice<\/dt><dd>KWD 0\.733/);

  assert.deepEqual(await record(school.id, invoice.id, operationId, recordForm()),
    { ok: true, message: 'Previously recorded as ' + payment.receiptReference + '. No money was moved.' });
  consumed(receipter, recordReads);
  assert.equal(entries, 1);
  assert.equal(await family.render(), shown);
  consumed(guardian, familyReads);
  const exact = await family.render(true);
  consumed(guardian, exactReads);
  assert.ok(exact.includes(payment.receiptReference));
  assert.match(exact, /Status<\/dt><dd>Recorded/);

  assert.deepEqual(await reverse(school.id, invoice.id, payment.id, reverseForm()),
    { ok: true, message: payment.receiptReference + ' was reversed in the ledger. No refund was sent.' });
  consumed(reverser, [['GET', membership], ['GET', staffInvoice], ['PUT', reversalPath]]);
  assert.equal(entries, 2);
  const after = await family.render();
  consumed(guardian, familyReads);
  assert.equal(after, shown.replace('Payments counted toward this balance</dt><dd>KWD 0.501',
    'Payments counted toward this balance</dt><dd>KWD 0.000').replace('Remaining on this invoice</dt><dd>KWD 0.733',
    'Remaining on this invoice</dt><dd>KWD 1.234').replace('Status</dt><dd>Recorded', 'Status</dt><dd>Reversed'));
  const reversedExact = await family.render(true);
  consumed(guardian, exactReads);
  assert.equal(reversedExact, exact.replace('Status</dt><dd>Recorded', 'Status</dt><dd>Reversed'));
  for (const html of [shown, exact, after, reversedExact]) {
    assert.doesNotMatch(html, /Synthetic internal reversal reason|synthetic-receipter|synthetic-reverser|reversedAt|2026-11-30T12:00:00Z/);
    assert.doesNotMatch(html, /<button[^>]*>(?:Pay now|Refund|Reverse|Record payment)</i);
  }
  await assert.rejects(session(unlinked).render(true), denied);
  consumed(unlinked, [['GET', membership], ['GET', familyInvoice]]);
  assert.deepEqual(revalidations, [invalidatePath, invalidatePath, invalidatePath]);
});
