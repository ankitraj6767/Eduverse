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
const id = (n: number) => '4b8dcb74-22a7-4fe4-9b03-' + String(n).padStart(12, '0');
const schoolId = id(1), studentId = id(2), anchor = id(120), target = id(121);
const student = '/workspace/' + schoolId + '/students/' + studentId;
const list = student + '/certificates', exact = list + '/' + target;
const api = '/api/v1/schools/' + schoolId + '/students/' + studentId + '/certificates';
const membership = '/api/v1/me/schools';
const token = 'fictional-certificate-reviewer';
const denied = new Error('fixture-not-found');
type Query = Record<string, string | string[]>;
const rows = Array.from({ length: 21 }, (_, i) => ({
  id: id(i + 101), kind: 'BONAFIDE', reference: 'FIXTURE-' + (i + 1), schoolLabel: 'Fictional school',
  studentLabel: 'Fictional student', academicYearLabel: 'Fictional year', classLabel: 'Fictional class',
  section: 'A', capturedOn: '2028-02-29', issuedOn: null, state: 'DRAFT', revision: 0,
}));

function fixture() {
  const cache = new Map<string, Record<string, unknown>>();
  const reads: string[] = [];
  let allowed = true;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'https://fixture-api.example.test');
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    reads.push(url.pathname + url.search);
    if (url.pathname === membership)
      return Response.json([{ id: schoolId, slug: 'fictional-school', displayName: 'Fictional school', permissions: ['certificates.review'] }]);
    if (url.pathname === api + '/capabilities')
      return allowed ? Response.json({ canDraft: false, canReview: true, canPublish: false, schoolToday: '2028-02-29',
        schoolLabel: 'Fictional school', studentLabel: 'Fictional student', eligibleYears: [] }) : new Response(null, { status: 403 });
    if (url.pathname === api) {
      assert.equal(url.searchParams.get('limit'), '21');
      const after = url.searchParams.get('after');
      return Response.json(rows.filter((row) => !after || row.id > after));
    }
    if (url.pathname === api + '/' + target + '/actions')
      return Response.json({ canApprove: false, canRelease: false, canWithdraw: false });
    assert.equal(url.pathname + url.search, api + '/' + target);
    return Response.json(rows[20]);
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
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
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      if (target.endsWith('/certificates/forms')) return {
        CertificateDraftForm: () => assert.fail('no draft authority'),
        CertificateTransitionForm: () => assert.fail('no exact approval authority'),
      };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'https://fixture-api.example.test' } });
    return module.exports;
  }
  const render = (route: string, search: Query = {}) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/students/[studentId]/certificates', route, 'page.tsx')) as {
      default: (input: { params: Promise<{ schoolId: string; studentId: string; certificateId?: string }>; searchParams: Promise<Query> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId, studentId, ...(route ? { certificateId: target } : {}) }), searchParams: Promise.resolve(search) })
      .then(renderToStaticMarkup);
  };
  return { reads, render, removeAccess: () => { allowed = false; } };
}

const query = (url: URL) => Object.fromEntries(url.searchParams);
function link(html: string, label: string) {
  const href = [...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, , text]) => text === label)?.[1];
  assert.ok(href, 'missing link ' + label);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}

test('exact staff certificate returns to the same student and originating certificate list page', async () => {
  const f = fixture();
  const first = await f.render('');
  assert.doesNotMatch(first, /FIXTURE-21/);
  const next = link(first, 'Next page');
  assert.deepEqual(query(next), { after: anchor });
  const later = await f.render('', query(next));
  const selected = link(later, 'FIXTURE-21');
  assert.equal(selected.pathname, exact);
  const before = f.reads.length;
  const detail = await f.render('[certificateId]', query(selected));
  assert.match(detail, /Reference FIXTURE-21/);
  assert.doesNotMatch(detail, /Review and confirm|Draft Bonafide/);
  const back = link(detail, 'Back to student certificates');
  assert.equal(back.pathname, list);
  assert.deepEqual(query(back), { after: anchor });
  assert.deepEqual(query(selected), { listAfter: anchor });
  assert.deepEqual(f.reads.slice(before), [membership, api + '/capabilities', api + '/' + target, api + '/' + target + '/actions']);
  const returned = await f.render('', query(back));
  assert.match(returned, /FIXTURE-21/);
  assert.doesNotMatch(returned, /FIXTURE-1</);
  assert.deepEqual(query(link(returned, 'First page')), {});
});

test('direct or unusable return hints do not affect exact certificate authority or its read', async () => {
  for (const listAfter of [undefined, ['wrong', anchor], 'invalid', target, id(122)]) {
    const f = fixture();
    const detail = await f.render('[certificateId]', listAfter === undefined ? {} : { listAfter });
    assert.match(detail, /Reference FIXTURE-21/);
    assert.deepEqual(query(link(detail, 'Back to student certificates')), {});
    assert.deepEqual(f.reads, [membership, api + '/capabilities', api + '/' + target, api + '/' + target + '/actions']);
  }
  const deniedStaff = fixture();
  deniedStaff.removeAccess();
  await assert.rejects(deniedStaff.render('[certificateId]', { listAfter: anchor }), denied);
  assert.deepEqual(deniedStaff.reads, [membership, api + '/capabilities']);
});
