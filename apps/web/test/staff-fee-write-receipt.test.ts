import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => 'b715dff1-9e17-4ac5-86d8-' + String(n).padStart(12, '0');
const schoolId = id(1), invoiceId = id(2), operationId = id(3), paymentId = id(4);
const receiptReference = 'RCPT-' + paymentId.replaceAll('-', '').toUpperCase();
const neighbor = 'RCPT-' + id(5).replaceAll('-', '').toUpperCase();
const invoice = '/api/v1/schools/' + schoolId + '/fee-invoices/' + invoiceId;
const ledger = invoice + '/recorded-payments';
const revalidate = '/workspace/' + schoolId + '/fees/invoices/' + invoiceId + '/recorded-payments';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-fee-staff';
const receivedOn = '2026-12-05';
const issuedAt = '2026-12-01T00:00:00Z';
const reversedAt = '2026-12-06T00:00:00Z';
const reason = 'Synthetic duplicate bookkeeping entry';
const baseReceipt = { id: paymentId, receiptReference, method: 'CASH', amountMinor: 501, receivedOn,
  createdAt: '2026-12-05T07:00:00Z' };
const receipt = (reversed: boolean) => ({ ...baseReceipt, reversed, reversedAt: reversed ? reversedAt : null });
const form = (values: Record<string, string>) => {
  const result = new FormData();
  for (const [name, value] of Object.entries(values)) result.set(name, value);
  return result;
};

// Real action, membership/invoice gate, and HTTP helpers. Only the session,
// Next runtime boundary, and upstream responses are supplied by this fixture.
function fixture(operation: 'record' | 'reverse', response: () => Response) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: Array<[string, string]> = [];
  const invalidated: string[] = [];
  const target = operation === 'record' ? ledger : ledger + '/' + paymentId + '/reverse';
  const method = operation === 'record' ? 'POST' : 'PUT';
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    assert.equal(new Headers(options?.headers).get('authorization'), 'Bearer ' + token);
    const m = options?.method;
    assert.ok(m);
    calls.push([m, url.pathname]);
    if (url.pathname === '/api/v1/me/schools') {
      assert.equal(m, 'GET');
      assert.equal(options?.body, undefined);
      return Response.json([{ id: schoolId, slug: 'synthetic-school', displayName: 'Synthetic school',
        permissions: ['fees.read', 'fees.payments.' + operation] }]);
    }
    if (url.pathname === invoice) {
      assert.equal(m, 'GET');
      assert.equal(options?.body, undefined);
      return Response.json({ invoice: { id: invoiceId, reference: 'SYNTHETIC-ISSUED', state: 'ISSUED',
        currency: 'KWD', currencyMinorDigits: 3, planId: id(6), studentId: id(7), createdAt: issuedAt, issuedAt, revision: 1 },
      lines: [{ label: 'Synthetic tuition', amountMinor: 1234, dueOn: '2026-12-07' }], totalMinor: 1234 });
    }
    assert.equal(url.pathname, target);
    assert.equal(m, method);
    assert.deepEqual(JSON.parse(String(options?.body)), operation === 'record' ?
      { operationId, method: 'CASH', amountMinor: 501, receivedOn } : { reason });
    return response();
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file,
      reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/cache') return { revalidatePath: (path: string) => invalidated.push(path) };
      if (name === 'next/navigation') return {
        notFound: () => { throw new Error('Unexpected fixture denial'); },
        redirect: () => { throw new Error('Unexpected fixture redirect'); },
      };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const actions = load(resolve(web, 'app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/actions.ts');
  return {
    calls, invalidated, expected: [['GET', '/api/v1/me/schools'], ['GET', invoice], [method, target]],
    run: () => operation === 'record'
      ? actions.recordReceivedPayment(schoolId, invoiceId, operationId, form({ amount: '0.501', method: 'CASH', receivedOn, confirmed: 'yes' }))
      : actions.reverseReceivedPayment(schoolId, invoiceId, paymentId, form({ reason, confirmed: 'yes' })),
  };
}

for (const operation of ['record', 'reverse'] as const) {
  for (const problem of ['partial status', 'ranged success', 'wrong media', 'foreign reference'] as const) {
    test(operation + ' cannot confirm an otherwise plausible receipt with ' + problem, async () => {
      const validStatus = operation === 'record' ? 201 : 200;
      const f = fixture(operation, () => {
        const body = receipt(operation === 'reverse');
        const encoded = JSON.stringify(problem === 'foreign reference' ? { ...body, receiptReference: neighbor } : body);
        return new Response(encoded, {
          status: problem === 'partial status' ? 206 : validStatus,
          headers: { 'Content-Type': problem === 'wrong media' ? 'text/plain' : 'application/json; charset=utf-8',
            ...(problem === 'ranged success' ? { 'Content-Range': 'bytes 0-10/100' } : {}) },
        });
      });
      const result = await f.run();
      assert.deepEqual(f.calls, f.expected);
      assert.deepEqual(f.invalidated, []);
      assert.deepEqual(result, operation === 'record'
        ? { ok: false, message: 'Recording could not be confirmed. Check the ledger and retry the same details; the original operation will be reused.' }
        : { ok: false, review: true, message: 'Reversal could not be confirmed. Check this receipt’s current status before doing anything else.' });
    });
  }
}

test('fresh 201, historical 200 replay after reversal, and exact 200 reversal remain distinct confirmations', async () => {
  for (const [operation, status, reversed, message] of [
    ['record', 201, false, 'Recorded as ' + receiptReference + '. No money was moved.'],
    ['record', 200, true, 'Previously recorded as ' + receiptReference + ' (this receipt was subsequently reversed).'],
    ['reverse', 200, true, receiptReference + ' was reversed in the ledger. No refund was sent.'],
  ] as const) {
    const f = fixture(operation, () => Response.json(receipt(reversed), { status }));
    assert.deepEqual(await f.run(), { ok: true, message });
    assert.deepEqual(f.calls, f.expected);
    assert.deepEqual(f.invalidated, [revalidate]);
  }
});
