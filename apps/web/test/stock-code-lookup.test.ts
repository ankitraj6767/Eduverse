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
const movements = detail + '/movements';
const exact = { id, code: 'PART-7', label: 'Synthetic part', unitLabel: 'boxes', quantity: 3, active: true, revision: 7 };
const movement = { id: otherId, itemRevision: 8, direction: 'RECEIPT', amount: 2, previousQuantity: 3,
  resultingQuantity: 5, movedOn: '2026-11-07', movedAt: '2026-11-07T09:00:00Z' };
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
  let movementRead = () => json([movement]);
  let movementWrite = () => json({ id: otherId, itemRevision: 8 }, 201);
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    if (url.pathname !== movements || options?.method !== 'GET') assert.equal(url.search, '');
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
    if (path === movements && method === 'POST') return movementWrite();
    if (path === movements && method === 'GET') {
      assert.deepEqual(Object.fromEntries(url.searchParams), { limit: '1', after: '7' });
      return movementRead();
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
  const actions = () => load(resolve(folder, 'actions.ts')) as typeof import('../app/workspace/[schoolId]/inventory-stock/actions');
  const prepare = (selection: string, direction: 'RECEIPT' | 'USED' = 'RECEIPT') =>
    actions().prepareStockChange({ school, exact: selection, draft: { kind: 'movement', item: id, expectedRevision: 7, direction, amount: 2 } });
  const confirm = (selection: string) => actions().confirmStockChange({ school, selection, confirmed: true });
  return { calls, submit, page, openTicket, prepare, confirm, withdrawRead() { lostRead = true; },
    movementRead(read: typeof movementRead) { movementRead = read; },
    movementWrite(write: typeof movementWrite) { movementWrite = write; } };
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

function selectFrom(html: string, label: string) {
  const href = [...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)]
    .find((match) => match[2] === label)?.[1];
  assert.ok(href, label);
  const url = new URL(href.replaceAll('&amp;', '&'), origin);
  assert.equal(url.origin, origin);
  assert.ok(!href.includes('PART-7') && !href.includes(id));
  assert.equal(url.pathname, '/workspace/' + school + '/inventory-stock');
  assert.deepEqual([...url.searchParams.keys()], ['selection']);
  return url.searchParams.get('selection')!;
}
async function chooseReceipt(f: ReturnType<typeof fixture>) {
  const found = await f.submit();
  assert.equal(found.kind, 'found');
  if (found.kind !== 'found') throw gone;
  const codeSelection = new URL(found.url, origin).searchParams.get('selection')!;
  const details = await f.page(codeSelection);
  assert.doesNotMatch(details, /Draft received units|Whole units received/);
  return selectFrom(details, 'Record received units');
}

test('dual-granted stock clerk can review received units for the exact code result without re-entering references', async () => {
  const f = fixture({ canManage: true });
  const receive = await chooseReceipt(f);
  assert.deepEqual(await f.openTicket(receive), { kind: 'receive', item: id, expectedRevision: 7 });
  assert.equal(await f.openTicket(receive, token, foreign), null);
  const page = await f.page(receive);
  assert.match(page, /Synthetic part/);
  assert.match(page, /Whole units received/);
  assert.doesNotMatch(page, /Change to review|Choose direction|Expected revision.*<input[^>]+stock-revision/);
  assert.ok(!f.calls.some(({ path }) => path === movements));
  assert.equal((await f.prepare(receive, 'USED')).kind, 'denied');
  const prepared = await f.prepare(receive);
  assert.equal(prepared.kind, 'ready');
  if (prepared.kind !== 'ready') throw gone;
  assert.deepEqual(prepared.movementBalance, { before: 3, after: 5, unitLabel: 'boxes' });
  assert.ok(!f.calls.some(({ path }) => path === movements));
  const result = await f.confirm(prepared.selection);
  assert.equal(result.kind, 'success');
  const effects = f.calls.filter(({ path }) => path === movements);
  assert.deepEqual(effects.map(({ method }) => method), ['POST', 'GET']);
  const body = effects[0]?.body as { operationId: string };
  assert.match(body.operationId, /^[0-9a-f-]{36}$/);
  assert.deepEqual(body, { direction: 'RECEIPT', amount: 2, expectedRevision: 7, operationId: body.operationId });
});

test('known-code receipt selection withholds a draft for stale, wrong, incomplete or no longer granted rows', async () => {
  const receive = await chooseReceipt(fixture({ canManage: true }));
  for (const settings of [
    { canManage: false }, { canRead: false, canManage: true },
    { canManage: true, detailReply: () => json({ ...exact, revision: 9 }) },
    { canManage: true, detailReply: () => json({ ...exact, id: otherId }) },
    { canManage: true, detailReply: () => json(exact, 206) },
    { canManage: true, loseReadAfterDetail: true },
  ]) {
    const f = fixture(settings);
    const page = await f.page(receive);
    assert.doesNotMatch(page, /Synthetic part|Draft received units|Whole units received|3 boxes/);
    assert.ok(!f.calls.some(({ path }) => path === movements));
    assert.notEqual((await f.prepare(receive)).kind, 'ready');
  }
});

test('a scoped known-code receipt needs a matching exact record and current dual grants; never resends', async () => {
  for (const kind of ['receipt-fragment', 'wrong-movement', 'late-read-loss', 'unknown', 'stale', 'early-read-loss']) {
    const f = fixture({ canManage: true });
    const receive = await chooseReceipt(f);
    const prepared = await f.prepare(receive);
    assert.equal(prepared.kind, 'ready');
    if (prepared.kind !== 'ready') throw gone;
    if (kind === 'receipt-fragment') f.movementWrite(() => json({ id: otherId, itemRevision: 8 }, 201,
      { ...noStore, 'Content-Range': 'bytes 0-9/10' }));
    if (kind === 'wrong-movement') f.movementRead(() => json([{ ...movement, id }]));
    if (kind === 'late-read-loss') f.movementRead(() => { f.withdrawRead(); return json([movement]); });
    if (kind === 'unknown') f.movementWrite(() => new Response(null, { status: 503 }));
    if (kind === 'stale') f.movementWrite(() => new Response(null, { status: 409 }));
    if (kind === 'early-read-loss') f.withdrawRead();
    const outcome = await f.confirm(prepared.selection);
    assert.equal(outcome.kind, ['stale', 'early-read-loss'].includes(kind) ? 'denied' : 'uncertain');
    assert.doesNotMatch(JSON.stringify(outcome), new RegExp([id, otherId, 'Stock movement recorded', 'movementUrl', 'Retry this same review'].join('|')));
    assert.deepEqual(f.calls.filter(({ path }) => path === movements).map(({ method }) => method),
      kind === 'early-read-loss' ? [] : ['wrong-movement', 'late-read-loss'].includes(kind) ? ['POST', 'GET'] : ['POST']);
  }
});
