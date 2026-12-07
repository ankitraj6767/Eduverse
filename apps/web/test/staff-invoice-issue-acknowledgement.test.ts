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
const id = (n: number) => 'bca73aa7-16b2-48ab-ac63-' + String(n).padStart(12, '0');
const school = id(1), invoice = id(2), expectedRevision = 2;
const origin = 'http://127.0.0.1:8080', token = 'synthetic-invoice-issuer', membership = '/api/v1/me/schools';
const issuePath = '/api/v1/schools/' + school + '/fee-invoices/' + invoice + '/issue';
const staff = '/workspace/' + school + '/fees/invoices';
const family = '/workspace/' + school + '/my-invoices';
const recorded = { id: invoice, planId: id(3), studentId: id(4), reference: 'SYNTHETIC-INVOICE',
  currency: 'KWD', currencyMinorDigits: 3, state: 'ISSUED', revision: expectedRevision + 1,
  createdAt: '2026-11-28T08:00:00Z', issuedAt: '2026-11-28T10:00:00Z' };
const receipt = { invoice: recorded, lines: [{ label: 'Synthetic tuition', amountMinor: 1234, dueOn: '2026-12-01' }], totalMinor: 1234 };

function fixture(upstream: () => Response) {
  const modules = new Map<string, Record<string, unknown>>();
  const trace: Array<[string, string]> = [], invalidated: string[] = [];
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    const auth = new Headers(options?.headers);
    assert.equal(auth.get('authorization'), 'Bearer ' + token);
    assert.equal(auth.get('accept'), 'application/json');
    assert.ok(options?.method);
    trace.push([options.method, url.pathname]);
    if (url.pathname === membership) {
      assert.equal(options.method, 'GET');
      assert.equal(options.body, undefined);
      return Response.json([{ id: school, slug: 'synthetic-school', displayName: 'Synthetic school',
        permissions: ['fees.read', 'fees.issue'] }]);
    }
    assert.equal(url.pathname, issuePath);
    assert.equal(options.method, 'PUT');
    assert.equal(auth.get('content-type'), 'application/json');
    assert.deepEqual(JSON.parse(String(options.body)), { expectedRevision });
    return upstream();
  };
  function load(file: string): Record<string, unknown> {
    const previous = modules.get(file);
    if (previous) return previous;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file,
      reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/cache') return { revalidatePath: (path: string) => invalidated.push(path) };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'next/navigation') return { redirect: () => assert.fail('Unexpected issuance redirect') };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { appOrigin: () => origin, sessionToken: async () => token };
      return load([path, path + '.ts'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const actions = load(resolve(web, 'app/workspace/[schoolId]/fees/invoices/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/fees/invoices/actions.ts');
  return {
    trace, invalidated,
    async issue() {
      const form = new FormData();
      form.set('confirm', 'on');
      form.set('expectedRevision', String(expectedRevision));
      return actions.issueDraft(school, invoice, form);
    },
  };
}

const oneIssue = [['GET', membership], ['PUT', issuePath]];
const unknown = { kind: 'error', message: 'We could not confirm the change. Check the invoice list before trying again.' };

for (const [description, init] of [
  ['queued status', { status: 202 }],
  ['partial status', { status: 206 }],
  ['ranged success', { status: 200, headers: { 'Content-Range': 'bytes 0-99/200' } }],
  ['wrong media', { status: 200, headers: { 'Content-Type': 'text/plain; charset=utf-8' } }],
] as const) {
  test('invoice issuance does not confirm a plausible issued body with ' + description, async () => {
    const f = fixture(() => Response.json(receipt, init));
    const actual = await f.issue();
    assert.deepEqual(f.trace, oneIssue);
    assert.deepEqual(actual, unknown);
    assert.deepEqual(f.invalidated, []);
  });
}

test('a complete JSON 200 confirms the exact issue revision and refreshes only invoice views', async () => {
  const f = fixture(() => Response.json(receipt, { headers: { 'Content-Type': 'Application/JSON; charset=UTF-8' } }));
  assert.deepEqual(await f.issue(), { kind: 'success',
    message: 'Invoice issued in the linked family portal. No notices were sent and no payment was charged.',
    saved: recorded });
  assert.deepEqual(f.trace, oneIssue);
  assert.deepEqual(f.invalidated, [staff, staff + '/' + invoice, family]);
});

test('a complete but mismatched receipt stays unconfirmed and native conflict still requires reload', async () => {
  for (const candidate of [{ ...recorded, id: id(9) }, { ...recorded, revision: expectedRevision },
    { ...recorded, state: 'DRAFT', issuedAt: null }]) {
    const f = fixture(() => Response.json({ ...receipt, invoice: candidate }));
    assert.deepEqual(await f.issue(), unknown);
    assert.deepEqual(f.trace, oneIssue);
    assert.deepEqual(f.invalidated, []);
  }
  const f = fixture(() => new Response(null, { status: 409 }));
  assert.deepEqual(await f.issue(),
    { kind: 'conflict', message: 'This invoice was already issued or changed. Reload the current record before trying again.' });
  assert.deepEqual(f.trace, oneIssue);
  assert.deepEqual(f.invalidated, []);
});
