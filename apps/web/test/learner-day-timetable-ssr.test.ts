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
const requirePackage = createRequire(import.meta.url);
const schoolId = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const date = '2028-02-29';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-learner-day-only';
const membership = '/api/v1/me/schools';
const own = '/api/v1/schools/' + schoolId + '/my-student';
const day = '/api/v1/schools/' + schoolId + '/my-timetable/day?on=' + date;
const retry = '/workspace/' + schoolId + '/student/timetable?on=' + date;
const denied = new Error('Synthetic not found');
const loggedOut = new Error('Synthetic sign-in redirect');
const response = (data: unknown, status = 200) => Response.json(data, {
  status, headers: { 'Cache-Control': 'no-store', ...(status === 429 ? { 'Retry-After': '30' } : {}) },
});
const body = {
  schoolId, on: date, yearId: 'a6bc4f31-224b-4970-a096-5645bc5a7432',
  classId: 'a6bc4f31-224b-4970-a096-5645bc5a7433', termId: 'a6bc4f31-224b-4970-a096-5645bc5a7434',
  regularPeriods: [{
    id: 'a6bc4f31-224b-4970-a096-5645bc5a7431', subjectCode: 'MATH', subjectLabel: 'Synthetic algebra',
    startsAt: '08:40', endsAt: '09:25',
  }],
};
type Phase = 'initial' | 'date' | 'fresh';

function fixture(blocked?: Phase, status = 429, empty = false) {
  const calls: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  let ownReads = 0;
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.cache, 'no-store');
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer ' + token);
    const path = url.pathname + url.search;
    calls.push(path);
    if (path === membership)
      return response([{ id: schoolId, slug: 'learner-day-fixture', displayName: 'Exact school', permissions: [] }]);
    if (path === own) {
      const phase = ++ownReads === 1 ? 'initial' : 'fresh';
      return blocked === phase ? response({ private: 'Untrusted failure body' }, status) : response({ displayName: 'Fixture learner' });
    }
    assert.equal(path, day);
    return blocked === 'date' ? response({ private: 'Untrusted failure body' }, status) : response(empty ? { ...body, regularPeriods: [] } : body);
  };
  function load(file: string): Record<string, unknown> {
    const prior = modules.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
      },
    });
    assert.deepEqual(diagnostics, []);
    const mod = { exports: {} };
    modules.set(file, mod.exports);
    const read = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound: () => { throw denied; },
        redirect: (url: string) => { assert.equal(url, '/workspace'); throw loggedOut; },
      };
      if (!name.startsWith('.')) return requirePackage(name);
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
      read, mod, mod.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return mod.exports;
  }
  const page = load(resolve(web, portal, 'student/timetable/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/student/timetable/page.tsx');
  return {
    calls,
    open: async (query: Record<string, string | string[] | undefined> = { on: date }) =>
      renderToStaticMarkup(await page.default({ params: Promise.resolve({ schoolId }),
        searchParams: Promise.resolve(query) })),
  };
}

const stages: readonly [Phase, string[], RegExp][] = [
  ['initial', [membership, own], /Check student access again/],
  ['date', [membership, own, day], /Check this date again/],
  ['fresh', [membership, own, day, own], /Check this date again/],
];

for (const [stage, expected, label] of stages) test('rate-limited ' + stage + ' learner read keeps only the same selected date and neutral retry', async () => {
  const limited = fixture(stage);
  const html = await limited.open();
  assert.match(html, label);
  assert.ok(html.includes('href="' + retry + '"'));
  assert.doesNotMatch(html, /Synthetic algebra|Untrusted failure body|No regular periods are recorded|Check published school calendar/);
  assert.deepEqual(limited.calls, expected);
});

test('valid selected day still shows native periods; unauthorized responses do not become rate-limit recovery', async () => {
  const allowed = fixture();
  assert.match(await allowed.open(), /Synthetic algebra/);
  assert.deepEqual(allowed.calls, [membership, own, day, own]);
  for (const [stage, expected] of stages) {
    for (const status of [401, 403, ...(stage === 'date' ? [] : [404])]) {
      const unavailable = fixture(stage, status);
      await assert.rejects(unavailable.open(), status === 401 ? loggedOut : denied);
      assert.deepEqual(unavailable.calls, expected);
    }
  }
  const unavailable = fixture('date', 404);
  const html = await unavailable.open();
  assert.match(html, /Recorded regular periods could not be verified/);
  assert.doesNotMatch(html, /Check this date again|Synthetic algebra|No regular periods are recorded|Check published school calendar/);
  assert.deepEqual(unavailable.calls, [membership, own, day]);
});


test('a verified learner day links to its separate published calendar without fetching it on render', async () => {
  for (const empty of [false, true]) {
    const verified = fixture(undefined, 429, empty);
    const html = await verified.open();
    const href = html.match(/href="([^"]+)">Check published school calendar for this date<[/]a>/)?.[1];
    assert.ok(href);
    const calendar = new URL(href.replaceAll('&amp;', '&'), origin);
    assert.equal(calendar.pathname, '/workspace/' + schoolId + '/my-calendar');
    assert.deepEqual(Object.fromEntries(calendar.searchParams), { from: date, to: date });
    assert.match(html, /does not confirm publication, closures/);
    assert.match(html, empty ? /No regular periods are recorded/ : /Synthetic algebra/);
    assert.deepEqual(verified.calls, [membership, own, day, own]);
  }
  const unselected = fixture();
  const picker=await unselected.open({});
  assert.doesNotMatch(picker, /Check published school calendar/);
  assert.ok(picker.includes('href="/workspace/'+schoolId+'/student/timetable/today">Check recorded periods for school today</a>'));
  assert.deepEqual(unselected.calls, [membership, own]);
  const malformed = fixture();
  await assert.rejects(malformed.open({ on: ['2028-02-29', '2028-03-04'] }), denied);
  assert.deepEqual(malformed.calls, []);
});
