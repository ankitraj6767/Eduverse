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
const schoolId = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const yearId = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const classId = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const termId = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const other = 'ff1269f9-97cf-44b7-8f31-95bb57648a4f';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-own-timetable-only';
const member = '/api/v1/me/schools';
const school = '/api/v1/schools/' + schoolId;
const assignments = school + '/my-classes';
const nativeClass = school + '/academic-years/' + yearId + '/classes/' + classId;
const terms = nativeClass + '/timetable-terms';
const exact = nativeClass + '/terms/' + termId + '/my-regular-timetable';
const notFound = new Error('Synthetic not found');
const signedOut = new Error('Synthetic sign-in redirect');
const ownClass = { yearId, classId, label: 'Exact Class', section: 'A', yearLabel: 'Fixture Year',
  startsOn: '2025-06-01', endsOn: '2026-12-31', attendanceAvailable: false, canMarkAttendance: false };
const ownTerm = { id: termId, label: 'Term One', startsOn: '2025-07-01', endsOn: '2025-09-30' };
const payload = { schoolId, yearId, classId, termId, termStartsOn: ownTerm.startsOn, termEndsOn: ownTerm.endsOn, periods: [{
  id: '406ea8fd-d434-4b51-ab54-4b8e234a2d30', subjectCode: 'OWN', subjectLabel: 'Synthetic own period',
  weekday: 3, startsAt: '09:15', endsAt: '10:00',
}] };
const privateJson = (shape: unknown, status = 200, headers: Record<string, string> = {}) =>
  Response.json(shape, { status, headers: { 'Cache-Control': 'no-store', ...headers } });

function fixture({ assigned = () => privateJson([ownClass]), termReply = () => privateJson([ownTerm]), reply = () => privateJson(payload),permissions=['academics.read'] }: {
  assigned?: (number: number) => Response; termReply?: () => Response; reply?: () => Response; permissions?:string[];
} = {}) {
  const calls: string[] = [];
  const mods = new Map<string, Record<string, unknown>>();
  let assignedCount = 0;
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.cache, 'no-store');
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer ' + token);
    assert.equal(url.search, '');
    calls.push(url.pathname);
    if (url.pathname === member)
      return Response.json([{ id: schoolId, slug: 'own-regular-fixture', displayName: 'Exact school', permissions }]);
    if (url.pathname === assignments) return assigned(++assignedCount);
    if (url.pathname === terms) return termReply();
    assert.equal(url.pathname, exact);
    return reply();
  };
  function load(file: string): Record<string, unknown> {
    const prior = mods.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const mod = { exports: {} };
    mods.set(file, mod.exports);
    const read = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound: () => { throw notFound; },
        redirect: (url: string) => { assert.equal(url, '/workspace'); throw signedOut; },
      };
      if (!name.startsWith('.')) return loader(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token,key:()=>new Uint8Array(32).fill(3) };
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
  const page = load(resolve(web, portal, 'my-regular-timetable/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-regular-timetable/page.tsx');
  return {
    calls,
    open: async (selectedTerm: string | undefined, id = schoolId, extra = {}) =>
      renderToStaticMarkup(await page.default({ params: Promise.resolve({ schoolId: id }),
        searchParams: Promise.resolve({ year: yearId, class: classId, ...(selectedTerm ? { term: selectedTerm } : {}), ...extra }) })),
  };
}

test('assigned regular term chooser requires fresh exact assignment and never reads period data automatically', async () => {
  const f = fixture();
  const html = await f.open(undefined);
  assert.match(html, /Choose a term for your regular periods/);
  assert.match(html, /View my regular periods for Term One/);
  assert.doesNotMatch(html, /Synthetic own period/);
  assert.deepEqual(f.calls, [member, assignments, terms, assignments]);

  const revoked = fixture({ assigned: (n) => privateJson(n === 1 ? [ownClass] : []) });
  await assert.rejects(revoked.open(undefined), notFound);
  assert.deepEqual(revoked.calls, [member, assignments, terms, assignments]);

  const ranged = fixture({ termReply: () => privateJson([ownTerm], 200, { 'Content-Range': 'bytes 0-99/120' }) });
  assert.match(await ranged.open(undefined), /Regular timetable unavailable/);
  assert.deepEqual(ranged.calls, [member, assignments, terms]);
});

test('selected own regular term reads only the exact response, distinguishes zero, and retries the same scope', async () => {
  const f = fixture();
  assert.match(await f.open(termId), /Synthetic own period/);
  assert.deepEqual(f.calls, [member, assignments, exact]);
  const zero = fixture({ reply: () => privateJson({ ...payload, periods: [] }) });
  assert.match(await zero.open(termId), /No regular periods are recorded/);
  const partial = fixture({ reply: () => privateJson(payload, 206) });
  const html = await partial.open(termId);
  assert.match(html, /Regular timetable unavailable/);
  assert.match(html, new RegExp('year=' + yearId + '&amp;class=' + classId + '&amp;term=' + termId));
  assert.doesNotMatch(html, /Synthetic own period|No regular periods are recorded/);
  assert.deepEqual(partial.calls, [member, assignments, exact]);
});

test('broad permission is no fallback for own schedules, and current denial never displays rows or retry', async () => {
  const broad = fixture({ assigned: () => privateJson([]) });
  await assert.rejects(broad.open(termId), notFound);
  assert.deepEqual(broad.calls, [member, assignments]);
  const foreign = fixture();
  await assert.rejects(foreign.open(termId, other), notFound);
  assert.deepEqual(foreign.calls, [member]);
  const unknown = fixture();
  await assert.rejects(unknown.open(termId, schoolId, { raw: 'extra' }), notFound);
  assert.deepEqual(unknown.calls, []);
  for (const code of [401, 403, 404]) {
    const denied = fixture({ reply: () => privateJson({}, code) });
    await assert.rejects(denied.open(termId), code === 401 ? signedOut : notFound);
    assert.deepEqual(denied.calls, [member, assignments, exact]);
  }
});

test('original assigned lesson link requires the exact recurring teacher row and fresh assigned grant',async()=>{
 const denied=fixture();assert.doesNotMatch(await denied.open(termId),/Plan this original assigned lesson/);assert.deepEqual(denied.calls,[member,assignments,exact]);
 const permitted=fixture({permissions:['lesson_plans.assigned']});const html=await permitted.open(termId);
 assert.match(html,/Plan this original assigned lesson/);assert.match(html,/my-regular-timetable\/lesson-plan\?selection=/);
 assert.deepEqual(permitted.calls,[member,assignments,exact,member,assignments]);
 const revoked=fixture({permissions:['lesson_plans.assigned'],assigned:n=>privateJson(n===1?[ownClass]:[])});
 assert.doesNotMatch(await revoked.open(termId),/Plan this original assigned lesson/);
});
