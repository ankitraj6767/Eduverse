import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/contracts.ts';
import * as attendanceContracts from '../lib/attendance-contracts.ts';
import * as memberContracts from '../lib/member-contracts.ts';
import * as capabilities from '../lib/role-capabilities.ts';

const external = createRequire(import.meta.url);
const origin = 'https://eduverse.example.test';
const apiOrigin = 'https://eduverse-api.example.test';
const token = 'synthetic-role-actor';
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const role = '22a2bc75-3b94-4427-bde4-cc46b70cfd58';
const subject = 'synthetic-active-member';
const schoolPath = '/api/v1/schools/' + school;
const manage = contracts.ROLE_MANAGE_PERMISSION;

function load<T>(path: string, dependencies: Record<string, unknown>, fetchResponse: typeof fetch) {
  const source = new URL(path, import.meta.url);
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports', 'fetch', 'process'])((id: string) => {
    assert.ok(Object.hasOwn(dependencies, id), 'Unexpected dependency: ' + id);
    return dependencies[id];
  }, exports, fetchResponse, { env: { EDUVERSE_API_ORIGIN: apiOrigin } });
  return exports;
}

function fixture(reply: () => Response, permissions = [manage, 'students.read'], browserOrigin = origin) {
  const calls: Array<{ path: string; method: string; body: string | null }> = [];
  const revalidated: string[] = [];
  const fetchResponse: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, apiOrigin);
    assert.ok(init);
    assert.equal(init.cache, 'no-store');
    assert.equal(init.redirect, 'error');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer ' + token);
    const method = init.method ?? 'GET';
    const path = input.pathname;
    const body = init.body == null ? null : String(init.body);
    calls.push({ path, method, body });
    if (path === '/api/v1/me/schools' && method === 'GET') {
      return Response.json([{ id: school, slug: 'synthetic-school', displayName: 'Synthetic School', permissions }]);
    }
    if (path === schoolPath + '/roles' && method === 'GET') {
      return Response.json([{ id: role, label: 'Synthetic Directory Reader', permissions: ['students.read'], revision: 7 }]);
    }
    if (path === schoolPath + '/role-capabilities' && method === 'GET') {
      return Response.json([{ key: 'students.read', groupName: 'Students', label: 'View students' }]);
    }
    assert.equal(path, schoolPath + '/roles/' + role + '/members');
    assert.ok(method === 'PUT' || method === 'DELETE');
    assert.deepEqual(JSON.parse(body ?? ''), { subject });
    return reply();
  };
  const api = load<typeof import('../lib/api.ts')>('../lib/api.ts', {
    'server-only': {}, zod: external('zod'), './contracts': contracts,
    './attendance-contracts': attendanceContracts, './member-contracts': memberContracts,
  }, fetchResponse);
  const catalog = load<typeof import('../lib/role-capabilities-api.ts')>('../lib/role-capabilities-api.ts', {
    'server-only': {}, './api': api, './role-capabilities': capabilities,
  }, fetchResponse);
  const actions = load<typeof import('../app/workspace/[schoolId]/roles/actions.ts')>(
    '../app/workspace/[schoolId]/roles/actions.ts', {
      'next/cache': { revalidatePath: (path: string) => revalidated.push(path) },
      'next/headers': { headers: async () => new Headers({ origin: browserOrigin }) },
      '../../../../lib/api': api,
      '../../../../lib/auth': { appOrigin: () => origin, sessionToken: async () => token },
      '../../../../lib/contracts': contracts,
      '../../../../lib/role-capabilities': capabilities,
      '../../../../lib/role-capabilities-api': catalog,
    }, fetchResponse);
  async function assign(operation: 'grant' | 'revoke') {
    const form = new FormData();
    form.set('subject', subject);
    form.set('operation', operation);
    return actions.assignSchoolRole(school, role, form);
  }
  return { calls, revalidated, assign };
}

for (const [operation, method] of [['grant', 'PUT'], ['revoke', 'DELETE']] as const) {
  const expectedCalls = [
    { path: '/api/v1/me/schools', method: 'GET', body: null },
    { path: schoolPath + '/roles', method: 'GET', body: null },
    { path: schoolPath + '/role-capabilities', method: 'GET', body: null },
    { path: schoolPath + '/roles/' + role + '/members', method, body: JSON.stringify({ subject }) },
  ];

  test('role ' + operation + ' does not confirm or refresh from a ranged 204', async () => {
    const result = fixture(() => new Response(null, { status: 204, headers: { 'Content-Range': 'bytes 0-4/8' } }));
    assert.deepEqual(await result.assign(operation), {
      kind: 'error', message: 'We could not confirm the change. Check the identity subject before retrying the same action.',
    });
    assert.deepEqual(result.calls, expectedCalls);
    assert.deepEqual(result.revalidated, []);
  });

  test('role ' + operation + ' confirms the native 204, but not other success statuses', async () => {
    const valid = fixture(() => new Response(null, { status: 204 }));
    assert.deepEqual(await valid.assign(operation), {
      kind: 'success', message: operation === 'grant' ? 'The member now has this role.' : 'The member no longer has this role.',
    });
    assert.deepEqual(valid.calls, expectedCalls);
    assert.deepEqual(valid.revalidated, ['/workspace', '/workspace/' + school, '/workspace/' + school + '/roles']);
    for (const status of [200, 202, 206]) {
      const unexpected = fixture(() => new Response(null, { status }));
      assert.equal((await unexpected.assign(operation)).kind, 'error');
      assert.deepEqual(unexpected.calls, expectedCalls);
      assert.deepEqual(unexpected.revalidated, []);
    }
  });
}

test('role receipt cannot change origin or active actor permission checks', async () => {
  const crossOrigin = fixture(() => new Response(null, { status: 204 }), undefined, 'https://other.example.test');
  assert.equal((await crossOrigin.assign('grant')).kind, 'error');
  assert.deepEqual(crossOrigin.calls, []);
  const denied = fixture(() => new Response(null, { status: 204 }), ['students.read']);
  assert.equal((await denied.assign('revoke')).kind, 'error');
  assert.deepEqual(denied.calls, [{ path: '/api/v1/me/schools', method: 'GET', body: null }]);
  assert.deepEqual(denied.revalidated, []);
});
