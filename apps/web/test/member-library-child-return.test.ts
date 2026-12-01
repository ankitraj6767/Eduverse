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

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '86b48640-aba4-4d1b-98d9-' + String(n).padStart(12, '0');
const school = id(1), memberSchool = { id: school, slug: 'fictional-school', displayName: 'Fictional school' };
const people = Array.from({ length: 25 }, (_, i) => ({ studentId: id(i + 10), displayName: 'Fictional child ' + (i + 1) }));
const after = people[23]!.studentId, selected = people[24]!;
const workspace = '/workspace/' + school, api = '/api/v1/schools/' + school;
const exactHistory = api + '/my-library/reservations/children/' + selected.studentId + '?limit=25';
const denied = new Error('fixture-not-found');

function fixture() {
  const reads: string[] = [];
  const cache = new Map<string, Record<string, unknown>>();
  let token = 'fictional-family-session', current = true;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    reads.push(url.pathname + url.search);
    if (url.pathname === '/api/v1/me/schools') return Response.json([memberSchool]);
    if (url.pathname === api + '/my-library/reservations/capabilities')
      return Response.json({ enabled: false, canReadLinkedChildren: true });
    if (url.pathname === api + '/my-recognition/capabilities') return new Response(null, { status: 404 });
    if (url.pathname === api + '/my-children') {
      assert.equal(url.searchParams.get('limit'), '25');
      const cursor = url.searchParams.get('after');
      return Response.json((current ? people : people.slice(0, 24)).filter(({ studentId }) => !cursor || studentId > cursor));
    }
    assert.equal(url.pathname + url.search, exactHistory);
    return Response.json([{ id: id(90), bookId: id(91), title: 'Fictional held edition', state: 'WAITING',
      position: 1, expiresOn: '2028-02-29', revision: 0 }]);
  };
  function load(file: string): Record<string, unknown> {
    const known = cache.get(file);
    if (known) return known;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token, key: () => Buffer.alloc(32, 19) };
      if (target.endsWith('/reservations/confirmation'))
        return { LibraryReservationConfirmation: () => assert.fail('linked hold is read-only') };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }
  const render = (route: string, query: Record<string, string> = {}) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]', route, 'page.tsx')) as {
      default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) }).then(renderToStaticMarkup);
  };
  return { reads, render, revoke: () => { current = false; }, switchSession: () => { token = 'different-fictional-session'; } };
}

function link(html: string, name: string) {
  const tag = [...html.matchAll(/<a ([^>]+)>([^<]+)<\/a>/g)].find(([, attrs, label]) =>
    label === name || attrs.includes('aria-label="' + name + '"'));
  const href = tag?.[1]?.match(/href="([^"]+)"/)?.[1];
  assert.ok(href, 'missing link ' + name);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}
const query = (url: URL) => Object.fromEntries(url.searchParams);
const reservations = 'my-library/reservations';

test('linked-child reservation history returns to the authorized child chooser page, not the start', async () => {
  const f = fixture();
  const start = await f.render('my-children');
  const later = link(start, 'Next page');
  assert.deepEqual(query(later), { after });
  const pick = await f.render('my-children', query(later));
  const chosen = link(pick, 'View library reservations for ' + selected.displayName);
  const history = await f.render(reservations, query(chosen));
  assert.match(history, /Fictional held edition/);
  assert.doesNotMatch(history, /Fictional child 25|Review cancellation|Confirm reservation/);
  const back = link(history, 'Choose another linked child');
  assert.equal(back.pathname, workspace + '/my-children');
  assert.deepEqual(query(back), { after });
  assert.equal(link(history, 'Back to library catalogue').pathname, workspace + '/my-library');
  const nextPick = await f.render('my-children', query(back));
  assert.match(nextPick, /Fictional child 25/);
  assert.doesNotMatch(nextPick, /Fictional child 1</);
  assert.deepEqual(query(link(nextPick, 'First page')), {});
  assert.equal(f.reads.filter((request) => request === exactHistory).length, 1);

  f.revoke();
  await assert.rejects(f.render(reservations, query(chosen)), denied);
  f.switchSession();
  await assert.rejects(f.render(reservations, query(chosen)), denied);
  assert.equal(f.reads.filter((request) => request === exactHistory).length, 1);
});
