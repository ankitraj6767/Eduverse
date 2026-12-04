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
const portal = 'app/workspace/[schoolId]';
const loader = createRequire(import.meta.url);
const school = '23997e77-5ec0-4b86-a1e6-eae0731cdd23';
const other = '413b408c-8dea-4891-8320-4c009948b3ac';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-inventory-summary-only';
const base = '/workspace/' + school + '/library';
const webPath = base + '/inventory-summary';
const member = '/api/v1/me/schools';
const cap = '/api/v1/schools/' + school + '/my-library/capability';
const books = '/api/v1/schools/' + school + '/library/books';
const api = '/api/v1/schools/' + school + '/library/inventory-summary';
const notFound = new Error('Synthetic not found');
const signedOut = new Error('Synthetic sign-in redirect');
const payload = { draftTitles: 105, publishedTitles: 0, archivedTitles: 1, activeCopies: 2, retiredCopies: 3 };
const zero = { draftTitles: 0, publishedTitles: 0, archivedTitles: 0, activeCopies: 0, retiredCopies: 0 };
const privateJson = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
  Response.json(body, { status, headers: { 'Cache-Control': 'no-store', ...extra } });

function fixture({ grant = 'library.read', enabled = true, reply = () => privateJson(payload) }: {
  grant?: string; enabled?: boolean; reply?: () => Response;
} = {}) {
  const calls: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer ' + token);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.body, undefined);
    assert.equal(init?.cache, 'no-store');
    if (url.pathname !== books) assert.equal(url.search, '');
    else assert.ok(url.searchParams.has('limit'));
    calls.push(url.pathname);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'inventory-fixture', displayName: 'Inventory fixture', permissions: [grant] }]);
    if (url.pathname === cap) return Response.json({ enabled });
    if (url.pathname === books) return Response.json([]);
    assert.equal(url.pathname, api);
    return reply();
  };
  function load(file: string): Record<string, unknown> {
    const old = modules.get(file);
    if (old) return old;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const mod = { exports: {} };
    modules.set(file, mod.exports);
    const loadModule = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return {
        notFound: () => { throw notFound; },
        redirect: (url: string) => { assert.equal(url, '/workspace'); throw signedOut; },
      };
      if (name === 'next/link') return ({ href, children, prefetch }: { href: string; children: ReactNode; prefetch?: boolean }) => {
        if (href === webPath) assert.equal(prefetch, false);
        return createElement('a', { href }, children);
      };
      if (!name.startsWith('.')) return loader(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      if (target === resolve(web, portal, 'my-report-cards/print-controls')) return { RevalidatePrivatePage: () => null };
      if (target === resolve(web, portal, 'homework/frame')) return {
        HomeworkFrame: ({ title, children }: { title: string; children: ReactNode }) =>
          createElement('main', null, createElement('h1', null, title), children),
      };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      loadModule, mod, mod.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } },
    );
    return mod.exports;
  }
  const summary = load(resolve(web, portal, 'library/inventory-summary/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/library/inventory-summary/page.tsx');
  const catalogue = load(resolve(web, portal, 'library/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/library/page.tsx');
  const args = (id: string, search: Record<string, string | undefined>) =>
    ({ params: Promise.resolve({ schoolId: id }), searchParams: Promise.resolve(search) });
  return {
    calls,
    open: async (id = school, search = {}) => renderToStaticMarkup(await summary.default(args(id, search))),
    browse: async () => renderToStaticMarkup(await catalogue.default(args(school, {}))),
  };
}

const exactTrace = [member, cap, api];
const counts = (html: string) => [...html.matchAll(/<dd>(\d+)<\/dd>/g)].map((match) => Number(match[1]));

test('catalogue links do not prefetch; selected staff SSR reads once and renders exact counts including zero', async () => {
  for (const grant of ['library.read', 'library.manage']) {
    const f = fixture({ grant });
    assert.match(await f.browse(), new RegExp('href="' + webPath + '">Open inventory summary'));
    assert.deepEqual(f.calls, [member, cap, books]);
    f.calls.length = 0;
    const view = await f.open();
    assert.match(view, /Recorded inventory/);
    assert.match(view, /not necessarily available to borrow/);
    assert.deepEqual(counts(view), [105, 0, 1, 2, 3]);
    assert.doesNotMatch(view, /Inventory summary unavailable|Check this inventory summary again/);
    assert.deepEqual(f.calls, exactTrace);
  }
  const empty = fixture({ reply: () => privateJson(zero) });
  assert.deepEqual(counts(await empty.open()), [0, 0, 0, 0, 0]);
  assert.deepEqual(empty.calls, exactTrace);
});

test('incomplete staff summary withholds every count and exposes only a manual same-school retry', async () => {
  for (const reply of [
    () => privateJson(payload, 206), () => privateJson(payload, 202),
    () => privateJson(payload, 200, { 'Content-Range': 'bytes 0-99/150' }),
    () => privateJson({ ...payload, draftTitles: -1 }), () => privateJson(payload, 503),
  ]) {
    const f = fixture({ reply });
    const view = await f.open();
    assert.match(view, /Inventory summary unavailable/);
    assert.deepEqual(counts(view), []);
    assert.doesNotMatch(view, /Recorded inventory|<dd>/);
    assert.match(view, new RegExp('href="' + webPath + '">Check this inventory summary again'));
    assert.deepEqual(f.calls, exactTrace);
  }
});

test('staff inventory SSR hard-denies lost permission, disabled module, foreign school and invalid scope before any fallback', async () => {
  for (const [grant, enabled, steps] of [['library.loans.read', true, [member]], ['library.read', false, [member, cap]]] as const) {
    const f = fixture({ grant, enabled });
    await assert.rejects(f.open(), notFound);
    assert.deepEqual(f.calls, steps);
  }
  const foreign = fixture();
  await assert.rejects(foreign.open(other), notFound);
  assert.deepEqual(foreign.calls, [member]);
  const scoped = fixture();
  await assert.rejects(scoped.open(school, { school: other }), notFound);
  assert.deepEqual(scoped.calls, []);
  for (const status of [401, 403, 404]) {
    const f = fixture({ reply: () => privateJson(payload, status) });
    await assert.rejects(f.open(), status === 401 ? signedOut : notFound);
    assert.deepEqual(f.calls, exactTrace);
  }
});
