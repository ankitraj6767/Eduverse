import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import type { FormEvent, ReactElement } from 'react';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-fee-recorder';
const id = (n: number) => '98543853-bca8-4df0-91a1-' + String(n).padStart(12, '0');
const school = id(1), invoice = id(2), issuedAt = '2026-11-28T08:00:00Z';
const member = '/api/v1/me/schools';
const invoicePath = '/api/v1/schools/' + school + '/fee-invoices/' + invoice;
const ledger = invoicePath + '/recorded-payments';
const ledgerView = '/workspace/' + school + '/fees/invoices/' + invoice + '/recorded-payments';
const key = 'eduverse-offline-fee-operation:' + school + ':' + invoice;
const formSource = resolve(web, 'app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/record-form.tsx');

function fixture(loseFirstReceipt = false) {
  const calls: string[] = [], revalidations: string[] = [], operationIds: string[] = [], minted: string[] = [];
  const storage = new Map<string, string>();
  const browserStore = {
    getItem: (name: string) => storage.get(name) ?? null,
    setItem: (name: string, value: string) => { storage.set(name, value); },
    removeItem: (name: string) => { storage.delete(name); },
  };
  const entries = new Map<string, { id: string; receiptReference: string }>();
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'), 'Bearer ' + token);
    calls.push(options?.method + ' ' + url.pathname);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'synthetic-school', displayName: 'Synthetic school',
      permissions: ['fees.read', 'fees.payments.record'] }]);
    if (url.pathname === invoicePath) return Response.json({
      invoice: { id: invoice, reference: 'SYNTHETIC-ISSUED', state: 'ISSUED', currency: 'KWD', currencyMinorDigits: 3,
        planId: id(3), studentId: id(4), createdAt: issuedAt, issuedAt, revision: 1 },
      lines: [{ label: 'Synthetic tuition', dueOn: '2026-12-07', amountMinor: 1234 }], totalMinor: 1234,
    });
    assert.equal(url.pathname, ledger);
    assert.equal(options?.method, 'POST');
    const data = JSON.parse(String(options?.body));
    const { operationId, ...details } = data;
    assert.deepEqual(details, { amountMinor: 501, method: 'CASH', receivedOn: '2026-11-29' });
    operationIds.push(operationId);
    const prior = entries.get(operationId);
    const receiptId = id(entries.size + 80);
    const receipt = prior ?? { id: receiptId, receiptReference: 'RCPT-' + receiptId.replaceAll('-', '').toUpperCase() };
    if (!prior) entries.set(operationId, receipt);
    if (loseFirstReceipt && operationIds.length === 1) return new Response(null, { status: 503 });
    return Response.json({ ...receipt, ...details, createdAt: issuedAt, reversed: false, reversedAt: null },
      { status: prior ? 200 : 201 });
  };
  const newUUID = () => {
    const value = id(minted.length + 60);
    minted.push(value);
    return value;
  };
  function mount() {
    const modules = new Map<string, Record<string, unknown>>();
    let stateIndex = 0;
    const initialReview = { storageReady: true, storageError: false, pending: false, recovery: false, result: null };
    const renderedState = Object.values(initialReview);
    const statusUpdates: Array<{ ok: boolean; message: string }> = [];
    // Invoke a real submit handler twice from the same rendered tree. Keep
    // state setters deferred to reproduce a queued handler before React commits.
    const react = {
      useState: () => [renderedState[stateIndex++], (value: unknown) => {
        if (value && typeof value === 'object' && 'ok' in value) statusUpdates.push(value as (typeof statusUpdates)[number]);
      }],
      useEffect: (effect: () => void) => effect(),
      useRef: (current: unknown) => ({ current }),
    };
    const browserFormData = function (form: FormData) { return form; };
    function load(file: string): Record<string, unknown> {
      const cached = modules.get(file);
      if (cached) return cached;
      const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file,
        reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022,
          jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, ignoreDeprecations: '6.0' } });
      assert.deepEqual(diagnostics, []);
      const module = { exports: {} };
      modules.set(file, module.exports);
      const from = (name: string): unknown => {
        if (name === 'server-only') return {};
        if (name === 'react' && file === formSource) return react;
        if (name === 'next/cache') return { revalidatePath: (path: string) => revalidations.push(path) };
        if (name === 'next/navigation') return { notFound: () => assert.fail('Unexpected fixture denial'),
          redirect: () => assert.fail('Unexpected fixture redirect') };
        if (!name.startsWith('.')) return external(name);
        const path = resolve(dirname(file), name);
        if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
        return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
      };
      compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process', 'sessionStorage', 'crypto', 'FormData'],
        { filename: file })(from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } },
        browserStore, { randomUUID: newUUID }, browserFormData);
      return module.exports;
    }
    const { RecordFeeForm } = load(formSource) as typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/record-form.tsx');
    const element = RecordFeeForm({ school, invoice, currency: 'KWD', digits: 3 }) as ReactElement<{
      onSubmit: (event: FormEvent<HTMLFormElement>) => Promise<void>;
    }>;
    return {
      statusUpdates,
      async submit() {
        const body = new FormData();
        for (const [name, value] of Object.entries({ amount: '0.501', method: 'CASH', receivedOn: '2026-11-29', confirmed: 'yes' }))
          body.set(name, value);
        let prevented = false;
        await element.props.onSubmit({ currentTarget: body, preventDefault: () => { prevented = true; } } as unknown as FormEvent<HTMLFormElement>);
        assert.equal(prevented, true);
      },
    };
  }
  return { mount, calls, revalidations, operationIds, minted, entries, storage };
}

const exactAttempt = ['GET ' + member, 'GET ' + invoicePath, 'POST ' + ledger];

test('a queued submit from the pre-success render cannot mint another operation after recording was confirmed', async () => {
  const f = fixture();
  const mounted = f.mount();
  await mounted.submit();
  assert.equal(mounted.statusUpdates[0]?.ok, true);
  assert.equal(f.storage.has(key), false);
  await mounted.submit();
  assert.deepEqual(f.calls, exactAttempt);
  assert.deepEqual(f.minted, [id(60)]);
  assert.deepEqual(f.operationIds, [id(60)]);
  assert.equal(f.entries.size, 1);
  assert.deepEqual(f.revalidations, [ledgerView]);

  // An explicitly new form after the original success is not held by its old latch.
  const nextReviewedForm = f.mount();
  await nextReviewedForm.submit();
  assert.equal(nextReviewedForm.statusUpdates[0]?.ok, true);
  assert.deepEqual(f.calls, [...exactAttempt, ...exactAttempt]);
  assert.deepEqual(f.minted, [id(60), id(61)]);
  assert.deepEqual(f.operationIds, [id(60), id(61)]);
  assert.equal(f.entries.size, 2);
  assert.deepEqual(f.revalidations, [ledgerView, ledgerView]);
});

test('an unconfirmed successful write can still be manually replayed with its retained exact operation', async () => {
  const f = fixture(true);
  const mounted = f.mount();
  await mounted.submit();
  assert.equal(mounted.statusUpdates[0]?.ok, false);
  assert.equal(f.storage.get(key), id(60));
  assert.deepEqual(f.revalidations, []);

  await mounted.submit();
  assert.equal(mounted.statusUpdates[1]?.ok, true);
  assert.match(mounted.statusUpdates[1].message, /^Previously recorded as /);
  assert.equal(f.storage.has(key), false);
  assert.deepEqual(f.calls, [...exactAttempt, ...exactAttempt]);
  assert.deepEqual(f.minted, [id(60)]);
  assert.deepEqual(f.operationIds, [id(60), id(60)]);
  assert.equal(f.entries.size, 1);
  assert.deepEqual(f.revalidations, [ledgerView]);
});
