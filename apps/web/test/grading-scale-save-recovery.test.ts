import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { ScaleReply } from '../app/workspace/[schoolId]/grading-scales/actions.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const route = 'app/workspace/[schoolId]/grading-scales';
const school = '31c190a2-1cd1-4d09-aadc-000000000001';
const baseId = '31c190a2-1cd1-4d09-aadc-000000000002';
const newId = '31c190a2-1cd1-4d09-aadc-000000000003';
const origin = 'https://eduverse.example', root = '/workspace/' + school + '/grading-scales';
const api = '/api/v1/schools/' + school + '/exam-grading-scales';
const bands = [{ minimumPercent: 0, gradeLabel: 'Base' }];
const base = { key: 'main-scale', label: 'Current scale', version: 1, id: baseId, bands };
const draft = { key: base.key, label: 'Reviewed scale', bands };
const receipt = { ...draft, id: newId, version: 2 };
type Submit = (previous: ScaleReply, data: FormData) => Promise<ScaleReply>;

function fixture(reply: () => Response, baseStatus = 200) {
  const calls: string[] = [], invalidations: string[] = [], redirects: string[] = [];
  let state: ScaleReply = { kind: 'idle' }, submit: Submit | undefined;
  const formData = new FormData();
  formData.set('confirm', 'on'); formData.set('key', draft.key); formData.set('label', draft.label);
  formData.set('minimumPercent', '0.00'); formData.set('gradeLabel', bands[0].gradeLabel);
  const request: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'), 'Bearer synthetic-grade-manager');
    calls.push(options?.method + ' ' + url.pathname);
    if (url.pathname === '/api/v1/me/schools' && options?.method === 'GET')
      return Response.json([{ id: school, slug: 'cedar', displayName: 'Synthetic Cedar', permissions: ['exams.manage'] }]);
    if (url.pathname === api + '/' + baseId && options?.method === 'GET')
      return Response.json(base, { status: baseStatus });
    assert.equal(url.pathname, api);
    assert.equal(options?.method, 'POST');
    assert.deepEqual(JSON.parse(String(options?.body)), { ...draft, expectedVersion: 1 });
    return reply();
  };
  const modules = new Map<string, Record<string, unknown>>();
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true },
    });
    assert.deepEqual(diagnostics, []);
    const mod: { exports: Record<string, unknown> } = { exports: {} };
    modules.set(file, mod.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'])((name: string) => {
      if (name === 'server-only' || name.endsWith('.css')) return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'next/cache') return { revalidatePath: (path: string) => invalidations.push(path) };
      if (name === 'next/navigation') return { redirect: (path: string): never => {
        redirects.push(path); throw new Error('synthetic redirect');
      } };
      if (name === 'react') {
        let index = 0;
        return {
          useActionState: (callback: Submit) => { submit = callback; return [state, () => {}, false]; },
          useRef: (value: unknown) => ({ current: value }),
          useState: (value: unknown) => [++index === 4 ? draft : typeof value === 'function' ? value() : value, () => {}],
          useSyncExternalStore: () => { index = 0; return true; },
        };
      }
      if (!name.startsWith('.')) return external(name);
      const absolute = resolve(dirname(file), name);
      if (absolute === resolve(web, 'lib/auth'))
        return { appOrigin: () => origin, sessionToken: async () => 'synthetic-grade-manager' };
      return load([absolute, absolute + '.ts', absolute + '.tsx'].find(existsSync) ?? absolute);
    }, mod, mod.exports, request, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return mod.exports;
  }
  const form = load(resolve(web, route, 'new/form.tsx')) as typeof import('../app/workspace/[schoolId]/grading-scales/new/form.tsx');
  return { calls, invalidations, redirects, render: () => renderToStaticMarkup(form.ScaleForm({ schoolId: school, existing: base, root })),
    async submit() { assert.ok(submit); state = await submit(state, formData); return state; },
  };
}
const before = ['GET /api/v1/me/schools', 'GET ' + api + '/' + baseId];

for (const [name, reply] of [
  ['timeout', () => { throw new DOMException('Synthetic timeout', 'TimeoutError'); }],
  ['ambiguous upstream response', () => new Response(null, { status: 503 })],
  ['non-exact success receipt', () => Response.json({ ...receipt, version: 3 }, { status: 201 })],
  ['accepted but unconfirmed save', () => Response.json(receipt, { status: 202 })],
] as const) {
  test('immutable grade scale save needs the catalogue before retry after ' + name, async () => {
    const f = fixture(reply);
    assert.match(f.render(), /<button type="submit" class="button">Save immutable version/);
    const result = await f.submit();
    assert.equal(result.kind, 'uncertain');
    const html = f.render();
    assert.match(html, /Could not confirm whether this grading scale version was saved/);
    assert.match(html, /<button type="submit" class="button" disabled="">Save immutable version/);
    assert.match(html, /<button type="button" class="button secondary" disabled="">Back to bands/);
    assert.ok(html.includes('href="' + root + '">Review latest versions'));
    assert.equal(await f.submit(), result, 'already queued callbacks must not resend');
    assert.deepEqual(f.calls, [...before, 'POST ' + api]);
    assert.deepEqual(f.invalidations, []);
    assert.deepEqual(f.redirects, []);
  });
}

test('exact grade scale save still invalidates the catalogue and redirects to the created exact version', async () => {
  const f = fixture(() => Response.json(receipt, { status: 201 }));
  f.render();
  await assert.rejects(f.submit(), /synthetic redirect/);
  assert.deepEqual(f.calls, [...before, 'POST ' + api]);
  assert.deepEqual(f.invalidations, [root]);
  assert.deepEqual(f.redirects, [root + '/' + newId]);
});

test('definitive grade scale version conflict and pre-write base outage stay distinct', async () => {
  const conflict = fixture(() => new Response(null, { status: 409 }));
  conflict.render();
  assert.equal((await conflict.submit()).kind, 'conflict');
  assert.deepEqual(conflict.calls, [...before, 'POST ' + api]);
  assert.match(conflict.render(), /Another version already exists/);
  const baseUnavailable = fixture(() => { throw new Error('no POST expected'); }, 503);
  baseUnavailable.render();
  assert.equal((await baseUnavailable.submit()).kind, 'error');
  assert.deepEqual(baseUnavailable.calls, before);
  assert.doesNotMatch(baseUnavailable.render(), /Could not confirm whether this grading scale version was saved/);
  for (const status of [400, 401, 403, 404]) {
    const denied = fixture(() => new Response(null, { status }));
    denied.render();
    assert.equal((await denied.submit()).kind, 'error');
    assert.deepEqual(denied.calls, [...before, 'POST ' + api]);
    assert.deepEqual(denied.invalidations, []);
    assert.deepEqual(denied.redirects, []);
  }
});
