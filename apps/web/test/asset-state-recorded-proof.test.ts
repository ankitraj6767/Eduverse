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
const id = (n: number) => '027e1393-2e36-4f33-b784-' + String(n).padStart(12, '0');
const school = id(1), category = id(2), asset = id(3), event = id(4);
const origin = 'http://127.0.0.1:8080', token = 'synthetic-asset-staff';
const root = '/api/v1/schools/' + school + '/inventory/assets';
const exact = root + '/categories/' + category + '/items/' + asset;
const events = exact + '/state-events', caps = root + '/capabilities', member = '/api/v1/me/schools';
const row = {
  id: event, assetRevision: 7, beforeState: 'OUT_OF_SERVICE', afterState: 'RETIRED',
  changedOn: '2026-11-10', changedAt: '2026-11-10T09:00:00Z',
};
const draft = { kind: 'asset-state', category, asset, expectedRevision: 6, state: 'RETIRED' } as const;
const privateReply = (data: unknown, status = 200, extra = {}) =>
  Response.json(data, { status, headers: { 'Cache-Control': 'no-store', ...extra } });

function fixture() {
  const calls: string[] = [], writes: unknown[] = [];
  const secret = new Uint8Array(32).fill(71);
  let capable = { canRead: true, canManage: true };
  let expectedTarget: 'RETIRED' | 'AVAILABLE' = 'RETIRED';
  let onLedger: () => Response | Promise<Response> = () => privateReply([row]);
  let onPost = () => privateReply({ id: event, assetRevision: 7 }, 201);
  const mockFetch = async (url: URL, options: RequestInit) => {
    assert.equal(url.origin, origin);
    assert.equal(options.cache, 'no-store');
    assert.equal(new Headers(options.headers).get('Authorization'), 'Bearer ' + token);
    calls.push(options.method + ' ' + url.pathname + url.search);
    if (options.method === 'POST') {
      assert.equal(url.pathname, events);
      assert.equal(url.search, '');
      const input = JSON.parse(String(options.body));
      const operationId = input.operationId;
      assert.deepEqual(input, { state: expectedTarget, expectedRevision: 6, operationId });
      assert.match(operationId, /^[0-9a-f-]{36}$/);
      writes.push(input);
      return onPost();
    }
    assert.equal(options.method, 'GET');
    if (url.pathname === member) return privateReply([{ id: school, slug: 'synthetic-school', displayName: 'Synthetic', permissions: [] }]);
    if (url.pathname === caps) return privateReply(capable);
    if (url.pathname === exact) return privateReply({ id: asset, categoryId: category, categoryLabel: 'Synthetic category',
      label: 'Synthetic asset', tag: 'SYNTHETIC.1', state: 'OUT_OF_SERVICE', registeredOn: '2026-11-01', revision: 6 });
    assert.equal(url.pathname, events);
    assert.deepEqual(Object.fromEntries(url.searchParams), { after: '6', limit: '1' });
    return onLedger();
  };
  const modules = new Map<string, Record<string, unknown>>();
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const compiled = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(compiled.diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const importPath = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (!name.startsWith('.')) return external(name);
      const location = resolve(dirname(file), name);
      if (location === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => origin, key: () => secret };
      return load([location, location + '.ts'].find(existsSync) ?? location);
    };
    compileFunction(compiled.outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      importPath, module, module.exports, mockFetch, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const actions = load(resolve(web, 'app/workspace/[schoolId]/inventory-assets/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/inventory-assets/actions');
  const ticket = load(resolve(web, 'lib/asset-register-ticket.ts')) as typeof import('../lib/asset-register-ticket');
  async function prepare(bound = true, next = draft.state as 'RETIRED' | 'AVAILABLE') {
    const target = bound ? await ticket.sealAssetRegister(secret, token, school, {
      kind: 'asset-target', asset, category, expectedRevision: 6,
    }) : undefined;
    expectedTarget = next;
    const proposal = { ...draft, state: next };
    const result = await actions.prepareAssetChange({ school, draft: proposal, target });
    assert.equal(result.kind, 'ready');
    if (result.kind !== 'ready') throw new Error('Expected synthetic review');
    assert.deepEqual(result.draft, proposal);
    assert.equal(writes.length, 0);
    calls.length = 0;
    return () => actions.confirmAssetChange({ school, selection: result.selection, confirmed: true });
  }
  return { calls, writes, prepare, setRead(read: boolean) { capable = { ...capable, canRead: read }; },
    ledger(read: typeof onLedger) { onLedger = read; }, post(reply: typeof onPost) { onPost = reply; } };
}

test('exact asset review does not claim a state change from a mismatched event receipt', async () => {
  const f = fixture(), confirm = await f.prepare();
  f.post(() => privateReply({ id: id(99), assetRevision: 7 }, 201));
  const result = await confirm();
  assert.equal(result.kind, 'denied');
  assert.doesNotMatch(JSON.stringify(result), new RegExp([asset, event, id(99), 'recorded'].join('|')));
  assert.equal(f.writes.length, 1);
  assert.deepEqual(f.calls, ['GET ' + member, 'GET ' + caps, 'POST ' + events, 'GET ' + events + '?after=6&limit=1']);
});

test('exact asset retirement verifies the ledger event and rechecks current dual grants', async () => {
  const f = fixture(), confirm = await f.prepare();
  const result = await confirm();
  assert.equal(result.kind, 'saved');
  if (result.kind === 'saved') {
    assert.equal(result.revision, 7);
    assert.ok(result.url?.startsWith('/workspace/' + school + '/inventory-assets?selection='));
  }
  assert.equal(f.writes.length, 1);
  assert.deepEqual(f.calls, ['GET ' + member, 'GET ' + caps, 'POST ' + events,
    'GET ' + events + '?after=6&limit=1', 'GET ' + member, 'GET ' + caps]);
});

test('no claim from a partial, stale, unavailable or unauthorized recorded event', async () => {
  for (const read of [
    () => privateReply([row], 206),
    () => privateReply([row], 200, { 'Content-Range': 'bytes 0-1/80' }),
    () => privateReply([{ ...row, beforeState: 'AVAILABLE', afterState: 'OUT_OF_SERVICE' }]),
    () => privateReply([{ ...row, assetRevision: 8 }]),
    () => privateReply([]),
    () => new Response(null, { status: 403 }),
    () => new Response(null, { status: 503 }),
  ]) {
    const f = fixture(), confirm = await f.prepare();
    f.ledger(read);
    const result = await confirm();
    assert.equal(result.kind, 'denied');
    assert.doesNotMatch(JSON.stringify(result), new RegExp([asset, event, 'recorded'].join('|')));
    assert.equal(f.writes.length, 1);
  }
});

test('retain loss-of-grant boundaries and the existing manage-only same-operation replay', async () => {
  const early = fixture(), earlyConfirm = await early.prepare();
  early.setRead(false);
  assert.equal((await earlyConfirm()).kind, 'denied');
  assert.equal(early.writes.length, 0);
  const late = fixture(), lateConfirm = await late.prepare();
  late.ledger(() => { late.setRead(false); return privateReply([row]); });
  assert.equal((await lateConfirm()).kind, 'denied');
  assert.equal(late.writes.length, 1);

  const writer = fixture();
  writer.setRead(false);
  const confirm = await writer.prepare(false);
  writer.post(() => new Response(null, { status: 503 }));
  assert.equal((await confirm()).kind, 'error');
  writer.post(() => privateReply({ id: event, assetRevision: 7 }, 200));
  const settled = await confirm();
  assert.equal(settled.kind, 'saved');
  if (settled.kind === 'saved') assert.equal(settled.url, undefined);
  assert.equal(writer.writes.length, 2);
  assert.deepEqual(writer.writes[0], writer.writes[1]);
  assert.ok(!writer.calls.includes('GET ' + exact));
  assert.ok(!writer.calls.some(call => call.startsWith('GET ' + events)));
});

test('explicit same-operation replay verifies its immutable first event, not a later current state', async () => {
  const f = fixture(), confirm = await f.prepare(true, 'AVAILABLE');
  const saved = { ...row, afterState: 'AVAILABLE' };
  const later = { ...row, id: id(5), assetRevision: 8, beforeState: 'AVAILABLE', afterState: 'OUT_OF_SERVICE' };
  const recorded = [saved, later];
  f.post(() => new Response(null, { status: 503 }));
  const unknown = await confirm();
  assert.equal(unknown.kind, 'error');
  assert.doesNotMatch(unknown.message, /recorded|already/);
  assert.equal(f.writes.length, 1);
  assert.ok(!f.calls.some(call => call.startsWith('GET ' + events)));
  assert.equal(recorded.at(-1)?.afterState, 'OUT_OF_SERVICE');
  f.post(() => privateReply({ id: saved.id, assetRevision: saved.assetRevision }, 200));
  f.ledger(() => privateReply(recorded.filter(e => e.assetRevision > 6).slice(0, 1)));
  const observed = await confirm();
  assert.equal(observed.kind, 'saved');
  if (observed.kind === 'saved') {
    assert.equal(observed.revision, 7);
    assert.doesNotMatch(observed.message, /your earlier|first attempt|current state/);
  }
  assert.equal(f.writes.length, 2);
  assert.deepEqual(f.writes[0], f.writes[1]);
  assert.equal(f.calls.filter(call => call === 'GET ' + events + '?after=6&limit=1').length, 1);
});
