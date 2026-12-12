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
const external = createRequire(import.meta.url);
const id = (n: number) => '4ccd92a0-4f86-4ecb-8d34-' + String(n).padStart(12, '0');
const school = { id: id(1), slug: 'synthetic', displayName: 'Synthetic school', permissions: [] };
const after = id(10);
const card = id(11);
const year = id(12);
const term = id(13);
const childAfter = id(20);
const linked = id(21);
const token = 'synthetic-own-token';
const base = '/workspace/' + school.id + '/my-report-cards';
const root = '/api/v1/schools/' + school.id;
const list = root + '/my-report-cards';
const exactRoot = root + '/academic-years/' + year + '/terms/' + term + '/my-report-card';
const exact = exactRoot + '/exact';
const chooser = root + '/my-children';
const origin = 'http://127.0.0.1:8080';
const denied = new Error('Synthetic scope no longer available');
const expired = new Error('Synthetic session expired');

function scenario(reproof: 403 | 503 | 'timeout' | 'newer' | 'wrong-term' | 'unchanged' | 'withdrawn' | 'incomplete' | 'wrong-media',
  opts: { initialNewer?: boolean; guardian?: boolean; loseLinkOnFollow?: boolean; wrongDetailMedia?: boolean;
    wrongFirstListMedia?: boolean; firstLinkProof?: 401 | 403 | 404 | 429 | 503 | 504 | 'partial' | 'range' | 'timeout' | 'missing' } = {}) {
  const calls: string[] = [];
  const childSuffix = opts.guardian ? '/children/' + linked : '';
  let listReads = 0;
  let linkedReads = 0;
  let availabilityReads = 0;
  const summary = (version: number) => ({
    cursor: card, yearId: year, termId: term,
    termLabel: 'Synthetic term', templateLabel: 'Synthetic private template', version,
  });
  const fetchFixture: typeof fetch = async (target, options) => {
    assert.ok(target instanceof URL);
    assert.equal(target.origin, origin);
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('authorization'), 'Bearer ' + token);
    const path = target.pathname;
    calls.push(path);
    if (path === '/api/v1/me/schools') return Response.json([school]);
    if (path === root + '/my-student') return Response.json({ displayName: 'Synthetic private learner' });
    if (opts.guardian && path === chooser) {
      assert.deepEqual(Object.fromEntries(target.searchParams), { limit: '25', after: childAfter });
      linkedReads++;
      const rows = [{ studentId: linked, displayName: 'Synthetic private learner' }];
      if (linkedReads === 1) {
        const initial = opts.firstLinkProof;
        if (typeof initial === 'number') return new Response('Internal synthetic cause', { status: initial });
        if (initial === 'partial') return Response.json(rows, { status: 206 });
        if (initial === 'range') return Response.json(rows, { headers: { 'Content-Range': 'items 0-0/2' } });
        if (initial === 'timeout') throw new DOMException('Internal synthetic cause', 'TimeoutError');
        if (initial === 'missing') return Response.json([{ ...rows[0], studentId: id(22) }]);
      }
      return Response.json(opts.loseLinkOnFollow && linkedReads > 1 ? [] : rows);
    }
    if (path === list + childSuffix) {
      assert.deepEqual(Object.fromEntries(target.searchParams), { limit: '21', after });
      listReads++;
      if (listReads === 2 && !opts.initialNewer) {
        if (reproof === 'timeout') throw new DOMException('Internal synthetic cause', 'TimeoutError');
        if (typeof reproof === 'number') return new Response('Internal synthetic cause', { status: reproof });
        if (reproof === 'wrong-term') return Response.json([{ ...summary(3), termId: id(14) }]);
        if (reproof === 'unchanged') return Response.json([summary(2)]);
        if (reproof === 'withdrawn') return Response.json([]);
        if (reproof === 'incomplete') return Response.json([summary(3)], { status: 206 });
        if (reproof === 'wrong-media') return new Response(JSON.stringify([summary(3)]), {
          headers: { 'Content-Type': 'text/plain' },
        });
      }
      const rows = [summary(listReads === 1 && !opts.initialNewer ? 2 : 3)];
      if (opts.wrongFirstListMedia && listReads === 1) return new Response(JSON.stringify(rows), {
        headers: { 'Content-Type': 'text/plain' },
      });
      return Response.json(rows);
    }
    assert.equal(path, exactRoot + childSuffix + '/exact');
    const version = new Headers(options?.headers).get('X-Eduverse-Report-Version');
    assert.equal(new Headers(options?.headers).get('X-Eduverse-Report-Cursor'), card);
    const wrongMedia = opts.wrongDetailMedia && listReads === 1;
    if (!wrongMedia && listReads === 1 && !opts.initialNewer) {
      assert.equal(version, '2');
      return new Response(null, { status: 404 });
    }
    const detailVersion = wrongMedia ? 2 : 3;
    assert.equal(version, String(detailVersion));
    const body = {
      version: detailVersion, studentName: 'Synthetic private learner', classLabel: 'Class A', section: 'A',
      termLabel: 'Synthetic term', templateLabel: 'Synthetic private template',
      sections: [{ kind: 'TEACHER_REMARKS', heading: 'Remarks' }], exams: [], attendance: [],
      teacherRemarks: 'Synthetic private remark', principalRemarks: null,
    };
    if (wrongMedia) return new Response(JSON.stringify(body), {
      headers: { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' },
    });
    return Response.json(body, { headers: { 'Content-Type': 'Application/JSON; charset=utf-8', 'Cache-Control': 'no-store' } });
  };
  const cache = new Map<string, Record<string, unknown>>();
  function load(file: string): Record<string, unknown> {
    const existing = cache.get(file);
    if (existing) return existing;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const imports = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound: () => { throw denied; },
        redirect: (path: string) => { assert.equal(path, '/workspace'); throw expired; },
      };
      if (name.endsWith('.module.css')) return {};
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, key: () => new Uint8Array(32) };
      if (path === resolve(web, 'lib/family-report-availability-session'))
        return { reportAvailabilitySession: async () => { availabilityReads++; return null; } };
      if (path === resolve(web, 'lib/family-report-availability-ticket')) return {};
      if (name === './availability-check') return { ReportAvailabilityCheck: () => createElement('b', null, 'Availability control') };
      if (name === './pdf-button') return { ReportPdfButton: ({ children, printControl }: { children?: ReactNode; printControl?: ReactNode }) =>
        [createElement('button', { key: 'download' }, 'Download PDF'), createElement('div', { key: 'report' }, printControl, children)] };
      if (name === '../../../mark') return { EduverseMark: () => null };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      imports, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } },
    );
    return module.exports;
  }
  const entry = load(resolve(web, 'app/workspace/[schoolId]/my-report-cards/page.tsx')) as {
    default: (props: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
  };
  return {
    calls,
    availabilityReads: () => availabilityReads,
    async render(version: string, selectedQuery?: Record<string, string>) {
      return renderToStaticMarkup(await entry.default({
        params: Promise.resolve({ schoolId: school.id }),
        searchParams: Promise.resolve(selectedQuery ?? {
          ...(opts.guardian ? { mode: 'children', child: linked, childAfter } : { mode: 'student' }), after, report: card, version,
        }),
      }));
    },
  };
}

const firstSequence = ['/api/v1/me/schools', root + '/my-student', list, exact, list];
function assertPrivateReadWasWithheld(html: string) {
  assert.match(html, /id="checking-current-report-access"[^>]* role="status" hidden=""/);
  assert.doesNotMatch(html, /Synthetic private (learner|template|remark)|Internal synthetic cause/);
  assert.doesNotMatch(html, /Released report card|Print report card|Download PDF|Availability control|Open report card/);
}
function expectQuery(html: string, label: string, query: Record<string, string>) {
  const href = [...html.matchAll(/href="([^"]+)">([^<]+)<\/a>/g)].find((m) => m[2]?.trim() === label)?.[1];
  assert.ok(href, label);
  const url = new URL(href.replaceAll('&amp;', '&'), origin);
  assert.equal(url.pathname, base);
  const parsed = Object.fromEntries(url.searchParams);
  assert.deepEqual(parsed, query);
  return parsed;
}
for (const unavailable of [503, 'timeout'] as const) {
  test('own release reproof ' + unavailable + ' preserves the exact retry and manually selected replacement', async () => {
    const f = scenario(unavailable);
    const failed = await f.render('2');
    assert.match(failed, /Could not verify this released report/);
    assert.doesNotMatch(failed, /A newer report version is available/);
    assertPrivateReadWasWithheld(failed);
    expectQuery(failed, 'Retry this report', { mode: 'student', after, report: card, version: '2' });
    expectQuery(failed, 'Back to released reports', { mode: 'student', after });
    assert.deepEqual(f.calls, firstSequence);

    const recovered = await f.render('2');
    assert.match(recovered, /A newer report version is available/);
    assertPrivateReadWasWithheld(recovered);
    expectQuery(recovered, 'Back to released reports', { mode: 'student', after });
    const afterRetry = [...firstSequence, ...firstSequence.slice(0, 3)];
    assert.deepEqual(f.calls, afterRetry);
    assert.equal(f.availabilityReads(), 0);

    const follow = expectQuery(recovered, 'Open current released report', { mode: 'student', after, report: card, version: '3' });
    const current = await f.render('3', follow); // click the explicit link, not an automatic fallback
    assert.match(current, /Synthetic private remark/);
    assert.deepEqual(f.calls, [...afterRetry, ...firstSequence.slice(0, 4)]);
  });
}
test('own release reproof does not treat revoked access as a temporary outage', async () => {
  const f = scenario(403);
  await assert.rejects(f.render('2'), (cause: unknown) => cause === denied);
  assert.deepEqual(f.calls, firstSequence);
  assert.equal(f.availabilityReads(), 0);
});

for (const firstLinkProof of ['partial', 'range', 'timeout', 429, 503, 504] as const) {
  test('exact guardian report preserves the selection when the first link proof is ' + firstLinkProof, async () => {
    const f = scenario('newer', { guardian: true, initialNewer: true, firstLinkProof });
    const firstRead = ['/api/v1/me/schools', chooser];
    const failed = await f.render('3');
    assertPrivateReadWasWithheld(failed);
    assert.match(failed, /No linked student or report was opened/);
    assert.doesNotMatch(failed, /A newer report version is available|Open current released report/);
    const retry = expectQuery(failed, 'Retry this selection',
      { mode: 'children', child: linked, childAfter, after, report: card, version: '3' });
    assert.deepEqual(f.calls, firstRead);
    assert.equal(f.availabilityReads(), 0);

    const report = await f.render('3', retry);
    assert.match(report, /Synthetic private remark/);
    assert.deepEqual(f.calls, [...firstRead, ...firstRead, list + '/children/' + linked,
      exactRoot + '/children/' + linked + '/exact']);
    assert.equal(f.availabilityReads(), 0);
  });
}

for (const firstLinkProof of [401, 403, 404, 'missing'] as const) {
  test('exact guardian report keeps authentication or denial for initial link proof ' + firstLinkProof, async () => {
    const f = scenario('newer', { guardian: true, initialNewer: true, firstLinkProof });
    await assert.rejects(f.render('3'), error => error === (firstLinkProof === 401 ? expired : denied));
    assert.deepEqual(f.calls, ['/api/v1/me/schools', chooser]);
    assert.equal(f.availabilityReads(), 0);
  });
}

test('guardian stale bookmark offers the current version of the same linked learner and both page cursors', async () => {
  const f = scenario('newer', { initialNewer: true, guardian: true });
  const first = await f.render('2');
  assert.match(first, /A newer report version is available/);
  assertPrivateReadWasWithheld(first);
  const scope = { mode: 'children', child: linked, childAfter, after };
  const selection = expectQuery(first, 'Open current released report', { ...scope, report: card, version: '3' });
  expectQuery(first, 'Back to released reports', scope);
  const firstRead = ['/api/v1/me/schools', chooser, list + '/children/' + linked];
  assert.deepEqual(f.calls, firstRead);
  assert.equal(f.availabilityReads(), 0);
  const report = await f.render('3', selection);
  assert.match(report, /Synthetic private remark/);
  assert.deepEqual(f.calls, [...firstRead, ...firstRead, exactRoot + '/children/' + linked + '/exact']);
});

test('guardian must still own the exact link when explicitly opening the current version after a replacement race', async () => {
  const f = scenario('newer', { guardian: true, loseLinkOnFollow: true });
  const first = await f.render('2');
  assertPrivateReadWasWithheld(first);
  const next = expectQuery(first, 'Open current released report',
    { mode: 'children', child: linked, childAfter, after, report: card, version: '3' });
  const childList = list + '/children/' + linked;
  assert.deepEqual(f.calls, ['/api/v1/me/schools', chooser, childList, exactRoot + '/children/' + linked + '/exact', childList]);
  await assert.rejects(f.render('3', next), error => error === denied);
  assert.deepEqual(f.calls.slice(-2), ['/api/v1/me/schools', chooser]);
});

for (const kind of ['wrong-term', 'unchanged', 'withdrawn', 'incomplete'] as const) {
  test('stale exact report offers no current link when same-scope replacement is ' + kind, async () => {
    const f = scenario(kind);
    await assert.rejects(f.render('2'), error => error === denied);
    assert.deepEqual(f.calls, firstSequence);
    assert.equal(f.availabilityReads(), 0);
  });
}

test('a non-JSON report list cannot offer a replacement release even when its rows look valid', async () => {
  const f = scenario('newer', { initialNewer: true, guardian: true, wrongFirstListMedia: true });
  const rendered = await f.render('2');
  assertPrivateReadWasWithheld(rendered);
  assert.doesNotMatch(rendered, /A newer report version is available|Open current released report/);
  assert.deepEqual(f.calls, ['/api/v1/me/schools', chooser, list + '/children/' + linked]);
  assert.equal(f.availabilityReads(), 0);
});

test('a non-JSON same-child reproof after a lost release cannot confirm a replacement', async () => {
  const f = scenario('wrong-media', { guardian: true });
  await assert.rejects(f.render('2'), error => error === denied);
  assert.deepEqual(f.calls, ['/api/v1/me/schools', chooser, list + '/children/' + linked,
    exactRoot + '/children/' + linked + '/exact', list + '/children/' + linked]);
  assert.equal(f.availabilityReads(), 0);
});

test('a non-JSON exact detail cannot render an HTML report or enable a PDF download', async () => {
  const f = scenario('newer', { guardian: true, wrongDetailMedia: true });
  const rendered = await f.render('2');
  assertPrivateReadWasWithheld(rendered);
  assert.match(rendered, /Could not verify this released report/);
  expectQuery(rendered, 'Retry this report', { mode: 'children', child: linked, childAfter, after, report: card, version: '2' });
  assert.deepEqual(f.calls, ['/api/v1/me/schools', chooser, list + '/children/' + linked,
    exactRoot + '/children/' + linked + '/exact']);
  assert.equal(f.availabilityReads(), 0);
});
