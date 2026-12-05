import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { stockCodeLookupInput } from '../lib/stock-register-contracts.ts';


const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const folder = resolve(web, 'app/workspace/[schoolId]/inventory-stock');
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '18fb5383-c059-4782-b33f-052a73d8f850';
const id = '61e43257-240e-4d4a-ada3-000000000001';
const otherId = '61e43257-240e-4d4a-ada3-000000000002';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-stock-staff';
const key = new Uint8Array(32).fill(44);
const api = '/api/v1/schools/' + school + '/inventory/stock';
const memberships = '/api/v1/me/schools';
const capabilities = api + '/capabilities';
const lookup = api + '/code-lookup';
const detail = api + '/items/' + id;
const exact = { id, code: 'PART-7', label: 'Synthetic part', unitLabel: 'boxes', quantity: 3, active: true, revision: 7 };
const unavailable = { kind: 'unavailable' };
const gone = new Error('Synthetic not found');
const noStore = { 'Cache-Control': 'no-store' };
const json = (v: unknown, status = 200, headers: HeadersInit = noStore) => Response.json(v, { status, headers });

type FixtureOptions = {
  canRead?: boolean; canManage?: boolean; member?: boolean; session?: boolean; requestOrigin?: string;
  capabilityReply?: () => Response; lookupReply?: () => Response; detailReply?: () => Response;
  loseReadAfterDetail?: boolean; loseSessionAfterLookup?: boolean;
};
function fixture({
  canRead = true, canManage = false, member = true, session = true, requestOrigin = origin,
  capabilityReply, lookupReply, detailReply, loseReadAfterDetail, loseSessionAfterLookup,
}: FixtureOptions = {}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: { method: string; path: string; body?: unknown }[] = [];
  let lostRead = false;
  let lostSession = false;
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    const body = typeof options?.body === 'string' ? JSON.parse(options.body) as unknown : undefined;
    const path = url.pathname, method = options?.method ?? '';
    calls.push({ method, path, body });

    if (path === memberships && method === 'GET') return json(member ? [{
      id: school, slug: 'synthetic-school', displayName: 'Synthetic School',
      permissions: [
        ...(canRead && !lostRead ? ['inventory.stock.read'] : []),
        ...(canManage ? ['inventory.stock.manage'] : []),
      ],
    }] : []);
    if (path === capabilities && method === 'GET') {
      return capabilityReply?.() ?? json({ canRead: canRead && !lostRead, canManage });
    }
    if (path === lookup && method === 'POST') {
      assert.deepEqual(body, { code: 'PART-7' });
      if (loseSessionAfterLookup) lostSession = true;
      return lookupReply?.() ?? json(exact);
    }
    if (path === detail && method === 'GET') {
      if (loseReadAfterDetail) lostRead = true;
      return detailReply?.() ?? json(exact);
    }
    assert.fail('Unexpected private stock request: ' + method + ' ' + path);
  };
  function load(file: string): Record<string, unknown> {
    const prior = modules.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const mod = { exports: {} };
    modules.set(file, mod.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })((name: string) => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw gone; }, redirect: () => { throw gone; } };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: requestOrigin }) };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) {
        return { key: () => key, appOrigin: () => origin, sessionToken: async () => session && !lostSession ? token : null };
      }
      if (name.endsWith('/print-controls')) return { RevalidatePrivatePage: () => null };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    }, mod, mod.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return mod.exports;
  }
  async function submit(data: string | FormData = ' part-7 ', selectedSchool = school) {
    const action = load(resolve(folder, 'code-lookup-action.ts')) as typeof import('../app/workspace/[schoolId]/inventory-stock/code-lookup-action.ts');
    const form = typeof data === 'string' ? new FormData() : data;
    if (typeof data === 'string') form.append('code', data);
    return action.lookupStockCode(selectedSchool, null, form);
  }
  async function page(selection?: string, selectedSchool = school) {
    const route = load(resolve(folder, 'page.tsx')) as typeof import('../app/workspace/[schoolId]/inventory-stock/page.tsx');
    return renderToStaticMarkup(await route.default({
      params: Promise.resolve({ schoolId: selectedSchool }), searchParams: Promise.resolve(selection ? { selection } : {}),
    }));
  }
  const openTicket = (sealed: string, who = token, selectedSchool = school) =>
    (load(resolve(web, 'lib/stock-register-ticket.ts')) as typeof import('../lib/stock-register-ticket.ts'))
      .openStockRegister(key, sealed, who, selectedSchool);
  return { calls, submit, page, openTicket };
}

test('typed stock code uses native ASCII and edge normalization without truncation', () => {
  for (const code of [' pArt-7 ', '\u2008PART-7\t', 'part-7']) assert.equal(stockCodeLookupInput.parse(code), 'PART-7');
  for (const code of ['pärt-7', 'north part', '_part', 'part\n7', 'part\u00a0', 'p'.repeat(41), '']) {
    assert.equal(stockCodeLookupInput.safeParse(code).success, false, code);
  }
  assert.equal(stockCodeLookupInput.parse('p'.repeat(40)), 'P'.repeat(40));
});
test('stock home offers an inert exact form to readers and no lookup to managers without read', async () => {
  const reader = fixture();
  const home = await reader.page();
  assert.match(home, /Find a stock item by code/);
  assert.match(home, /<input[^>]+id="stock-code-lookup"[^>]+disabled/);
  assert.match(home, /<button[^>]+disabled[^>]*>Check exact stock code<\/button>/);
  assert.deepEqual(reader.calls.map(call => call.path), [memberships, capabilities]);

  const manager = fixture({ canRead: false, canManage: true });
  assert.doesNotMatch(await manager.page(), /Find a stock item by code/);
  assert.deepEqual(await manager.submit(), unavailable);
  assert.ok(manager.calls.every(call => call.path === memberships || call.path === capabilities));
});
test('one exact code request, one owned-ID proof, and a separately revalidated read-only details page', async () => {
  const reader = fixture({ canManage: true });
  const found = await reader.submit();
  assert.equal(found.kind, 'found');
  if (found.kind !== 'found') throw gone;
  assert.equal(found.active, true);
  assert.match(found.url, new RegExp('^/workspace/' + school + '/inventory-stock\\?selection='));
  assert.ok(!found.url.includes(id) && !found.url.includes('PART-7'));
  const sealed = new URL(found.url, origin).searchParams.get('selection')!;
  assert.deepEqual(await reader.openTicket(sealed), { kind: 'code-item', item: id });
  assert.equal(await reader.openTicket(sealed, token, foreign), null);
  assert.equal(await reader.openTicket(sealed, 'other synthetic session'), null);
  assert.deepEqual(reader.calls.map(call => call.method + ' ' + call.path), [
    'GET ' + memberships, 'GET ' + capabilities, 'POST ' + lookup, 'GET ' + detail,
    'GET ' + memberships, 'GET ' + capabilities,
  ]);
  reader.calls.length = 0;
  const page = await reader.page(sealed);
  assert.match(page, /Stock item details/);
  assert.match(page, /Synthetic part/);
  assert.doesNotMatch(page, /View movement history|Draft an exact item change|low-stock cutoff/);
  assert.deepEqual(reader.calls.map(call => call.method + ' ' + call.path), [
    'GET ' + memberships, 'GET ' + capabilities, 'GET ' + capabilities, 'GET ' + detail, 'GET ' + capabilities,
  ]);
});
test('a verified retired item remains distinguishable from an unavailable exact lookup', async () => {
  const retired = { ...exact, active: false, quantity: 0 };
  const reader = fixture({ lookupReply: () => json(retired), detailReply: () => json(retired) });
  const found = await reader.submit();
  assert.equal(found.kind, 'found');
  if (found.kind !== 'found') throw gone;
  assert.equal(found.active, false);
  const result = await reader.page(new URL(found.url, origin).searchParams.get('selection')!);
  assert.match(result, /<dt>Status<\/dt><dd>Retired<\/dd>/);
});
test('invalid, foreign, cross-origin, no session and revoked proof never trigger a code search', async () => {
  const invalid = fixture();
  const repeated = new FormData();
  repeated.append('code', 'part-7');
  repeated.append('code', 'part-7');
  assert.deepEqual(await invalid.submit(repeated), unavailable);
  assert.deepEqual(await invalid.submit('part-7', 'malformed'), unavailable);
  assert.deepEqual(await invalid.submit('not a code'), unavailable);
  assert.deepEqual(invalid.calls, []);
  for (const [settings, selectedSchool] of [
    [{ requestOrigin: 'https://other.invalid' }, school], [{ session: false }, school],
    [{ member: false }, school], [{}, foreign], [{ canRead: false, canManage: true }, school],
    [{ capabilityReply: () => json({ canRead: true, canManage: false }, 206) }, school],
    [{ capabilityReply: () => json({ canRead: false, canManage: true }) }, school],
  ] as const) {
    const reader = fixture(settings);
    assert.deepEqual(await reader.submit('part-7', selectedSchool), unavailable);
    assert.ok(reader.calls.every(call => call.path === memberships || call.path === capabilities));
  }
});
test('misses, redirects, fragments, wrong codes and malformed hits stay equally unavailable without retries', async () => {
  for (const lookupReply of [
    () => new Response(null, { status: 404, headers: noStore }),
    () => Response.redirect(origin + detail),
    () => json(exact, 206),
    () => json(exact, 202),
    () => json(exact, 200, { ...noStore, 'Content-Range': 'bytes 0-9/10' }),
    () => json(exact, 200, { 'Cache-Control': 'public' }),
    () => new Response(JSON.stringify(exact), { headers: noStore }),
    () => json({ ...exact, code: 'PART-8' }),
    () => json({ ...exact, code: 'PART-7\n' }),
    () => json({ ...exact, extra: 'unapproved value' }),
    () => json({ ...exact, active: undefined }),
    () => new Response(' '.repeat(4096) + JSON.stringify(exact),
      { headers: { ...noStore, 'Content-Type': 'application/json' } }),
    () => new Response('{"id":', { headers: { ...noStore, 'Content-Type': 'application/json' } }),
  ]) {
    const reader = fixture({ lookupReply });
    assert.deepEqual(await reader.submit(), unavailable);
    assert.deepEqual(reader.calls.map(call => call.path), [memberships, capabilities, lookup]);
  }
});
test('exact wrong ID, code, version, partial detail, and lost authority never emit a destination', async () => {
  for (const settings of [
    { detailReply: () => json({ ...exact, id: otherId }) },
    { detailReply: () => json({ ...exact, code: 'PART-8' }) },
    { detailReply: () => json({ ...exact, revision: exact.revision + 1 }) },
    { detailReply: () => json(exact, 206) },
    { loseReadAfterDetail: true }, { loseSessionAfterLookup: true },
  ]) {
    const reader = fixture(settings);
    assert.deepEqual(await reader.submit(), unavailable);
    assert.equal(reader.calls.filter(call => call.path === lookup).length, 1);
    assert.equal(reader.calls.filter(call => call.path === detail).length, settings.loseSessionAfterLookup ? 0 : 1);
  }
});
test('the destination suppresses partial details and denies a now management-only session', async () => {
  const found = await fixture().submit();
  assert.equal(found.kind, 'found');
  if (found.kind !== 'found') throw gone;
  const selected = new URL(found.url, origin).searchParams.get('selection')!;
  const partial = fixture({ detailReply: () => json(exact, 200, { ...noStore, 'Content-Range': 'bytes 0-9/10' }) });
  assert.doesNotMatch(await partial.page(selected), /Synthetic part|Stock item details/);
  const manager = fixture({ canRead: false, canManage: true });
  await assert.rejects(manager.page(selected), gone);
  assert.equal(manager.calls.some(call => call.path === detail), false);
});
