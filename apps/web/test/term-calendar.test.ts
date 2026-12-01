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
import { termCalendarWindow } from '../lib/term-calendar-contracts.ts';

type Query = Record<string, string | string[] | undefined>;
type RoutedPage = (props: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Query>;
}) => Promise<ReactNode>;
const root = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const id = (value: number) => '96e0be19-f7e2-4bf8-bbb3-' + String(value).padStart(12, '0');
const school = { id: id(900), slug: 'synthetic-test', displayName: 'Synthetic school' };
const year = { id: id(901), label: 'Synthetic academic year', startsOn: '2027-01-01', endsOn: '2029-12-31' };
const term = { id: id(902), label: 'Synthetic term', startsOn: '2027-01-15', endsOn: '2028-04-09' };
const otherYear = { ...year, id: id(903), label: 'Overlapping year' };
const secondTerm = { ...term, id: id(904), label: 'Same dates different term' };
const selection = { year: year.id, term: term.id };
const api = '/api/v1/schools/' + school.id;
const academicApi = api + '/academic-years';
const base = '/workspace/' + school.id + '/curriculum';
const calendarApi = api + '/calendar-events';
const curriculumFile = resolve(root, 'app/workspace/[schoolId]/curriculum/page.tsx');
const calendarFile = resolve(root, 'app/workspace/[schoolId]/curriculum/calendar/page.tsx');
const denied = new Error('synthetic not found'), signedOut = new Error('synthetic sign-in required');
const firstWindow = { from: '2027-01-15', to: '2028-01-16', limit: '25' };
const event = (n: number, fields: Record<string, unknown> = {}) => ({
  id: id(n), yearId: year.id, yearLabel: year.label, classId: null,
  title: 'School closure ' + n, startsOn: firstWindow.from, endsOn: firstWindow.from,
  kind: 'CLOSURE', state: 'PUBLISHED', revision: 1, ...fields,
});

function fixture({
  permissions = ['academics.read', 'calendar.read'], token = 'synthetic-only-token',
  calendarReply = () => Response.json([event(70)]),
  termReply = () => Response.json([term, secondTerm]),
}: {
  permissions?: string[]; token?: string;
  calendarReply?: (query: Record<string, string>) => Response;
  termReply?: () => Response;
} = {}) {
  const modules = new Map<string, Record<string, unknown>>();
  const seen: { path: string; query: Record<string, string> }[] = [];
  const auth = { sessionToken: async () => token || null, key: () => new Uint8Array(32).fill(11) };
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    const record = { path: url.pathname, query: Object.fromEntries(url.searchParams) };
    seen.push(record);
    if (record.path === '/api/v1/me/schools') return Response.json([{ ...school, permissions }]);
    if (record.path === academicApi) return Response.json([year, otherYear]);
    if (record.path === academicApi + '/' + year.id + '/terms') return termReply();
    if (record.path === academicApi + '/' + otherYear.id + '/terms') return Response.json([]);
    if (record.path === academicApi + '/' + year.id + '/subjects') return Response.json([]);
    assert.equal(record.path, calendarApi);
    return calendarReply(record.query);
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const importPath = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound: () => { throw denied; },
        redirect: (where: string) => { assert.equal(where, '/workspace'); throw signedOut; },
      };
      if (name === 'next/link') return ({ children, href, ...rest }: {
        children?: ReactNode; href: string; className?: string; prefetch?: boolean; 'aria-label'?: string;
      }) => createElement('a', { href, className: rest.className, 'aria-label': rest['aria-label'] }, children);
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(root, 'lib/auth')) return auth;
      if (path === resolve(root, 'app/workspace/[schoolId]/curriculum/form')) return { CurriculumForm: () => null };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      importPath, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } },
    );
    return module.exports;
  }
  async function render(file: string, query: Query, schoolId: string) {
    const execute = load(file).default as RoutedPage;
    return renderToStaticMarkup(await execute({ params: Promise.resolve({ schoolId }), searchParams: Promise.resolve(query) }));
  }
  return {
    seen, calendarCalls: () => seen.filter(({ path }) => path === calendarApi),
    render: (query: Query = selection, schoolId = school.id) => render(calendarFile, query, schoolId),
    curriculum: () => render(curriculumFile, { year: year.id }, school.id),
  };
}

function nextFrom(markup: string) {
  const next = /href="([^"]+)"[^>]*>Next record page<\/a>/.exec(markup)?.[1];
  assert.ok(next);
  return Object.fromEntries(new URL(next.replaceAll('&amp;', '&'), 'https://eduverse.example').searchParams);
}

test('Curriculum opens its selected-term calendar only for exact existing academics and calendar authority', async () => {
  const f = fixture();
  const html = await f.curriculum();
  assert.ok(html.includes(base + '/calendar?year=' + year.id + '&amp;term=' + term.id));
  assert.match(html, /Calendar for Synthetic term/);
  assert.doesNotMatch(await fixture({ permissions: ['academics.read'] }).curriculum(), /Term calendar/);
  assert.doesNotMatch(await fixture({ termReply: () => Response.json([{ ...term, startsOn: '2026-12-31' }]) }).curriculum(),
    /Term calendar/);
});

test('entry point loads authenticated same-school window and only renders exact-year event overlap and scope', async () => {
  const f = fixture({ permissions: ['academics.read', 'calendar.manage'], calendarReply: () => Response.json([
    event(71, { title: 'Earlier-start overlap', startsOn: '2027-01-14' }),
    event(72, { title: 'Other year private event', yearId: otherYear.id, yearLabel: otherYear.label }),
    event(73, { title: 'Class event from approved source', classId: id(747), classLabel: 'Group X', section: 'P', kind: 'EVENT', state: 'DRAFT' }),
    event(74, { title: 'Closure on inclusive final day', startsOn: firstWindow.to, endsOn: firstWindow.to }),
  ]) });
  const html = await f.render();
  assert.deepEqual(f.calendarCalls(), [{ path: calendarApi, query: firstWindow }]);
  assert.match(html, /Synthetic academic year/);
  assert.match(html, /Synthetic term/);
  assert.match(html, /Earlier-start overlap/);
  assert.match(html, /Closure on inclusive final day/);
  assert.match(html, /Event · Class-specific: Group X · Section P · Draft/);
  assert.doesNotMatch(html, /Other year private event|Overlapping year/);
  assert.match(html, /records are not assigned to individual terms/);
  assert.doesNotMatch(html, />Publish<|Cancel draft|Next record page/);
});

test('invalid selections, missing grants, missing/foreign membership and absent term cannot fetch calendar', async () => {
  for (const query of [
    { ...selection, year: [year.id, otherYear.id] }, { ...selection, page: id(1) },
    { ...selection, after: id(1) }, { ...selection, window: '9999' }, { ...selection, window: '-1' },
    { year: otherYear.id, term: term.id }, { year: year.id, term: id(1) },
  ]) {
    const f = fixture();
    await assert.rejects(f.render(query), denied);
    assert.deepEqual(f.calendarCalls(), []);
  }
  for (const permissions of [['academics.read'], ['calendar.read'], []]) {
    const f = fixture({ permissions });
    await assert.rejects(f.render(), denied);
    assert.deepEqual(f.seen, [{ path: '/api/v1/me/schools', query: {} }]);
  }
  const f = fixture();
  await assert.rejects(f.render(selection, id(999)), denied);
  assert.deepEqual(f.calendarCalls(), []);
  const gone = fixture({ token: '' });
  await assert.rejects(gone.render(), signedOut);
  assert.deepEqual(gone.seen, []);
});

test('bounded raw keyset page advances across a first page with no selected-year records', async () => {
  const f = fixture({ calendarReply: (query) => query.after === undefined
    ? Response.json([...Array.from({ length: 24 }, (_, n) => event(n + 11, { yearId: otherYear.id })), event(35)])
    : Response.json([event(35, { title: 'Exact year on next page' })]) });
  const first = await f.render();
  assert.match(first, /No matching records on this page. Check the next page/);
  const next = nextFrom(first);
  assert.equal(next.term, term.id);
  assert.doesNotMatch(next.page, new RegExp(id(34)));
  const second = await f.render(next);
  assert.match(second, /Exact year on next page/);
  assert.match(second, /First page in this window/);
  assert.doesNotMatch(second, /Next record page/);
  assert.deepEqual(f.calendarCalls(), [
    { path: calendarApi, query: firstWindow },
    { path: calendarApi, query: { ...firstWindow, after: id(34) } },
  ]);
});

test('opaque token cannot move across term, date range, user or corrupted ticket', async () => {
  const f = fixture({ calendarReply: () => Response.json(Array.from({ length: 25 }, (_, n) => event(n + 10))) });
  const next = nextFrom(await f.render());
  await assert.rejects(f.render({ ...next, term: secondTerm.id }), denied);
  await assert.rejects(f.render({ ...next, window: '1' }), denied);
  const chunks = next.page.split('.');
  chunks[3] = (chunks[3][0] === 'a' ? 'b' : 'a') + chunks[3].slice(1);
  await assert.rejects(f.render({ ...next, page: chunks.join('.') }), denied);
  assert.equal(f.calendarCalls().length, 1);
  const different = fixture({ token: 'synthetic-other-actor-token' });
  await assert.rejects(different.render(next), denied);
  assert.deepEqual(different.calendarCalls(), []);
});

test('calendar endpoint authorization or invalid response never appears as a successful empty calendar', async () => {
  for (const res of [
    () => new Response(null, { status: 403 }),
    () => new Response(null, { status: 404 }),
    () => new Response(null, { status: 401 }),
    () => Response.json([], { status: 206 }),
    () => Response.json([], { headers: { 'Content-Range': 'items 0-0/2' } }),
    () => Response.json([event(70), event(40)]),
    () => Response.json([event(70), event(70)]),
    () => Response.json([event(70, { startsOn: '2027-01-01', endsOn: '2027-01-02' })]),
    () => Response.json([event(70, { yearId: undefined })]),
  ]) {
    const f = fixture({ calendarReply: res });
    await assert.rejects(f.render());
    assert.deepEqual(f.calendarCalls(), [{ path: calendarApi, query: firstWindow }]);
  }
  const noTerm = fixture({ termReply: () => Response.json([term], { status: 206 }) });
  await assert.rejects(noTerm.render());
  assert.deepEqual(noTerm.calendarCalls(), []);
});

test('date windows preserve boundaries and trustworthy empty state, including leap and terminal dates', async () => {
  const f = fixture({ calendarReply: () => Response.json([]) });
  const html = await f.render({ ...selection, window: '1' });
  assert.deepEqual(f.calendarCalls(), [{ path: calendarApi, query: { from: '2028-01-17', to: term.endsOn, limit: '25' } }]);
  assert.match(html, /No calendar records for this academic year overlap these dates/);
  assert.match(html, /Previous date window/);
  assert.doesNotMatch(html, /Next date window/);
  const max = { startsOn: '9999-12-30', endsOn: '9999-12-31' };
  assert.deepEqual(termCalendarWindow(max, max, 0), {
    from: max.startsOn, to: max.endsOn, previous: false, next: false,
  });
  assert.equal(termCalendarWindow(max, max, 1), null);
});
