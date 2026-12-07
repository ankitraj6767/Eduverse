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
const id = (n: number) => 'a04e8a0e-b2cb-4ce4-830c-' + String(n).padStart(12, '0');
const school = id(1), event = id(2), registration = id(3), operation = id(4);
const schoolApi = '/api/v1/schools/' + school;
const eventApi = schoolApi + '/my-calendar/events/' + event + '/registration';
const capabilities = schoolApi + '/calendar-event-registration/capabilities';
const origin = 'http://127.0.0.1:8080', appOrigin = 'https://synthetic.example';
const token = 'synthetic-learner', key = new Uint8Array(32).fill(41);
const range = { from: '2026-12-07', to: '2026-12-11' };

function fixture(mode: 'register' | 'cancel', ack: () => Response) {
  const calls: Array<[string, string]> = [];
  const modules = new Map<string, Record<string, unknown>>();
  const writing = mode === 'register' ? ['POST', eventApi] : ['PUT', eventApi + '/' + registration + '/cancellation'];
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    assert.equal(new Headers(options?.headers).get('authorization'), 'Bearer ' + token);
    const method = options?.method;
    assert.ok(method);
    calls.push([method, url.pathname]);
    if (url.pathname === '/api/v1/me/schools') {
      assert.equal(method, 'GET');
      return Response.json([{ id: school, slug: 'synthetic', displayName: 'Synthetic school', permissions: [] }]);
    }
    if (url.pathname === capabilities) {
      assert.equal(method, 'GET');
      return Response.json({ canReadCapacity: false, canManageCapacity: false, canRegisterSelf: true,
        canReadLinkedChildren: false, schoolToday: range.from });
    }
    assert.deepEqual([method, url.pathname], writing);
    assert.deepEqual(JSON.parse(String(options?.body)), mode === 'register' ? { operationId: operation } : { expectedRevision: 0 });
    return ack();
  };
  function load(file: string): Record<string, unknown> {
    const existing = modules.get(file);
    if (existing) return existing;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: appOrigin }) };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, key: () => key, appOrigin: () => appOrigin };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const actions = load(resolve(web, 'app/workspace/[schoolId]/my-calendar/registration/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/my-calendar/registration/actions.ts');
  const tickets = load(resolve(web, 'lib/member-event-registration-ticket.ts')) as
    typeof import('../lib/member-event-registration-ticket.ts');
  return {
    calls, expected: [['GET', '/api/v1/me/schools'], ['GET', capabilities], writing],
    async run() {
      const selection = await tickets.sealMemberEvent(key, token, school, mode === 'register'
        ? { kind: 'submit-register', event, range, operation }
        : { kind: 'submit-cancel', event, range, registration, revision: 0 });
      return actions.confirmOwnEventSeat({ school, selection, confirmed: true });
    },
    async currentSelection(url: string) {
      const next = new URL(url, appOrigin);
      assert.equal(next.pathname, '/workspace/' + school + '/my-calendar/registration');
      return tickets.openMemberEvent(key, token, school, next.searchParams.get('selection') ?? '');
    },
  };
}

const body = (mode: 'register' | 'cancel') => ({
  id: registration, state: mode === 'register' ? 'REGISTERED' : 'CANCELLED', revision: mode === 'register' ? 0 : 1,
});

for (const [mode, status, message] of [
  ['register', 201, 'Seat registration recorded.'],
  ['register', 200, 'Original registration receipt confirmed. Check your current seat status.'],
  ['cancel', 200, 'Seat registration cancelled.'],
] as const) {
  for (const problem of ['wrong media', 'missing media', 'ranged'] as const) {
    test(mode + ' ' + status + ' refuses an otherwise plausible ' + problem + ' seat receipt', async () => {
      const f = fixture(mode, () => new Response(new TextEncoder().encode(JSON.stringify(body(mode))), { status,
        headers: problem === 'wrong media' ? { 'Content-Type': 'text/plain' } : problem === 'missing media' ? {}
          : { 'Content-Type': 'application/json', 'Content-Range': 'bytes 0-19/120' },
      }));
      assert.deepEqual(await f.run(), mode === 'register'
        ? { kind: 'error', message: 'We could not verify registration. Retry this same review, not a duplicate.' }
        : { kind: 'denied', message: 'We could not verify cancellation. Check the current seat before trying again.' });
      assert.deepEqual(f.calls, f.expected);
    });
  }

  test(mode + ' ' + status + ' still confirms canonical JSON and links to the same reviewed event', async () => {
    const f = fixture(mode, () => Response.json(body(mode), { status,
      headers: { 'Content-Type': 'application/json; charset=utf-8' } }));
    const outcome = await f.run();
    assert.equal(outcome.kind, 'saved');
    if (outcome.kind !== 'saved') return;
    assert.equal(outcome.message, message);
    assert.deepEqual(await f.currentSelection(outcome.url), { kind: 'self', event, range });
    assert.deepEqual(f.calls, f.expected);
  });
}

test('a stale cancellation retains the current-seat recheck and never retries', async () => {
  const f = fixture('cancel', () => new Response(null, { status: 409 }));
  assert.deepEqual(await f.run(), { kind: 'denied',
    message: 'This seat changed or can no longer be cancelled. Check your current seat status.' });
  assert.deepEqual(f.calls, f.expected);
});
