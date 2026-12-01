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
import { openMemberEvent } from '../lib/member-event-registration-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '86b48640-aba4-4d1b-98d9-' + String(n).padStart(12, '0');
const school = id(1), event = id(102);
const range = { from: '2028-02-28', to: '2028-03-01', after: id(101) };
const token = 'fictional-family-session', key = Buffer.alloc(32, 19);
const path = '/workspace/' + school + '/my-calendar';
const root = '/api/v1/schools/' + school;
const picker = root + '/my-children', seats = root + '/my-calendar/events/' + event + '/registration/children/';
const calendarRequest = root + '/my-calendar?' + new URLSearchParams({ from: range.from, to: range.to, limit: '25', after: range.after });
const linked = Array.from({ length: 25 }, (_, i) => ({ studentId: id(i + 10), displayName: 'Fictional child ' + (i + 1) }));
const chooserAfter = linked[23]!.studentId, child = linked[24]!;
const selectorDenied = new Error('synthetic notFound');

function fixture() {
  const reads: string[] = [];
  const cache = new Map<string, Record<string, unknown>>();
  let current = token, allowed = true, eventVisible = true, calendarStatus = 200;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + current);
    reads.push(url.pathname + url.search);
    if (url.pathname === '/api/v1/me/schools')
      return Response.json([{ id: school, slug: 'fictional-school', displayName: 'Fictional School' }]);
    if (url.pathname === root + '/calendar-event-registration/capabilities')
      return Response.json({ canReadCapacity: false, canManageCapacity: false, canRegisterSelf: false, canReadLinkedChildren: true,
        schoolToday: '2028-02-29' });
    if (url.pathname === root + '/my-calendar') {
      assert.equal(url.pathname + url.search, calendarRequest);
      if (calendarStatus !== 200) return new Response(null, { status: calendarStatus });
      return Response.json([{ id: eventVisible ? event : id(103), kind: 'EVENT',
        title: eventVisible ? 'Fictional leap-day event' : 'Fictional replacement event',
        startsOn: '2028-02-29', endsOn: '2028-02-29', classLabel: 'Class 2', section: 'A' }]);
    }
    if (url.pathname === picker) {
      assert.equal(url.searchParams.get('limit'), '25');
      const anchor = url.searchParams.get('after');
      return Response.json((allowed ? linked : linked.slice(0, 24)).filter(({ studentId }) => !anchor || studentId > anchor));
    }
    assert.equal(url.pathname, seats + child.studentId);
    return Response.json({ enabled: true, accepting: false, seatAvailable: false, canRegister: false, canCancel: false,
      opensOn: '2028-02-24', closesOn: '2028-02-28', schoolToday: '2028-02-29', registration: null });
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw selectorDenied; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => current, key: () => key };
      if (target.endsWith('/registration/confirmation')) return { EventSeatConfirmation: () => assert.fail('linked seat is read-only') };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }
  const render = (route: string, query: Record<string, string>) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/my-calendar', route)) as {
      default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) }).then(renderToStaticMarkup);
  };
  return { reads, calendar: () => render('page.tsx', range), registration: (url: URL) =>
    render('registration/page.tsx', Object.fromEntries(url.searchParams)),
    changeSession: () => { current = 'different-fictional-session'; }, revoke: () => { allowed = false; },
    replaceEvent: () => { eventVisible = false; }, denyCalendar: () => { calendarStatus = 403; } };
}

function link(html: string, label: string) {
  const found = [...html.matchAll(/<a ([^>]+)>([^<]+)<\/a>/g)].find(([, attrs, text]) =>
    text === label || attrs.includes('aria-label="' + label + '"'));
  assert.ok(found, 'missing link ' + label);
  const href = found[1]!.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}

test('a linked child seat returns to its verified chooser page and exact school-local calendar range', async () => {
  const f = fixture();
  const entry = link(await f.calendar(), 'View registration for Fictional leap-day event');
  const chooser = link(await f.registration(entry), 'Choose a linked child');
  const originalFirst = await f.registration(chooser);
  const second = link(originalFirst, 'Next page');
  const selectedLink = link(await f.registration(second), 'View seat for ' + child.displayName);
  const selected = await f.registration(selectedLink);
  assert.match(selected, /Linked child seat/);
  assert.match(selected, /dateTime="2028-02-29">2028-02-29/);
  assert.doesNotMatch(selected, /Review registration|Review cancellation|Confirm/);
  const calendarBack = link(selected, 'Back to school calendar');
  assert.equal(calendarBack.pathname, path);
  assert.deepEqual(Object.fromEntries(calendarBack.searchParams), range);
  const back = link(selected, 'Choose another linked child');
  const returned = await openMemberEvent(key, token, school, back.searchParams.get('selection')!);
  assert.deepEqual(returned, { kind: 'children', event, range, after: chooserAfter });
  const readback = await f.registration(back);
  assert.match(readback, new RegExp(child.displayName));
  assert.doesNotMatch(readback, /Fictional child 1</);
  const first = link(readback, 'First page');
  assert.deepEqual(await openMemberEvent(key, token, school, first.searchParams.get('selection')!),
    { kind: 'children', event, range });
  assert.equal(f.reads.filter((request) => request.startsWith(seats)).length, 1);
  assert.equal(f.reads.at(-2), picker + '?limit=25&after=' + chooserAfter);
  assert.equal(f.reads.at(-1), calendarRequest);

  f.revoke();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.filter((request) => request.startsWith(seats)).length, 1);
  f.changeSession();
  await assert.rejects(f.registration(back), selectorDenied);
});

test('leaving the current calendar page gives a neutral way back from a previously linked child seat', async () => {
  const f = fixture();
  const entry = link(await f.calendar(), 'View registration for Fictional leap-day event');
  const chooser = link(await f.registration(entry), 'Choose a linked child');
  const second = link(await f.registration(chooser), 'Next page');
  const selectedLink = link(await f.registration(second), 'View seat for ' + child.displayName);
  assert.match(await f.registration(selectedLink), /Linked child seat/);
  f.replaceEvent();

  const start = f.reads.length;
  const unavailable = await f.registration(selectedLink);
  assert.match(unavailable, /Event registration is no longer available from this calendar page/);
  assert.doesNotMatch(unavailable, /Fictional leap-day event|Fictional replacement event|Fictional child|Linked child seat|Seat status|Confirm|Review registration|Review cancellation/);
  const back = link(unavailable, 'Back to school calendar');
  assert.equal(back.pathname, path);
  assert.deepEqual(Object.fromEntries(back.searchParams), range);
  assert.deepEqual(f.reads.slice(start), ['/api/v1/me/schools', root + '/calendar-event-registration/capabilities',
    picker + '?limit=25&after=' + chooserAfter, calendarRequest]);
  assert.match(await f.calendar(), /Fictional replacement event/);

  f.denyCalendar();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), calendarRequest);
  f.revoke();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), picker + '?limit=25&after=' + chooserAfter);
  f.changeSession();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), root + '/calendar-event-registration/capabilities');
});
