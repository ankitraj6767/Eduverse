import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { compileFunction } from 'node:vm';
import { createRequire } from 'node:module';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { calendarDay } from '../lib/calendar-event-contracts.ts';
import { schoolIdSchema } from '../lib/contracts.ts';
import { CHILD_PAGE_SIZE } from '../lib/guardian-contracts.ts';
import { memberTransportUrl } from '../lib/member-transport-contracts.ts';
import { adjacentMemberTripDays, MEMBER_TRIP_LIMIT, memberTransportTripUrl } from '../lib/member-transport-trip-contracts.ts';
import type { TransportTripResult } from '../lib/member-transport-trip-api.ts';
import { memberTransportTripQuery, memberTripWindow, withinMemberTripWindow, privateTransportTrip,
  exactTransportTripDay, memberTransportTrips } from '../lib/member-transport-trip-contracts.ts';
import { openTransportTripSelection, sealTransportTripSelection } from '../lib/member-transport-trip-ticket.ts';
import { sealTransportSelection } from '../lib/member-transport-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const other = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const row = { serviceOn: '2024-02-28', routeLabel: 'Fixture route', stopLabel: 'Old recorded stop',
  direction: 'PICKUP', state: 'ENDED', attendance: 'BOARDED', scheduledTime: '07:25', timezone: 'Asia/Kolkata' };

test('only exact day rows and authoritative 31-day windows validate', () => {
  const window = memberTripWindow.parse({ schoolToday: '2024-03-02', earliestDay: '2024-01-31', timezone: 'Asia/Kolkata' });
  assert.ok(withinMemberTripWindow(window, '2024-01-31'));
  assert.ok(withinMemberTripWindow(window, '2024-03-02'));
  assert.ok(!withinMemberTripWindow(window, '2024-03-03'));
  assert.ok(!withinMemberTripWindow(window, '2024-01-30'));
  assert.ok(!memberTripWindow.safeParse({ ...window, earliestDay: '2024-02-01' }).success);
  assert.deepEqual(privateTransportTrip.parse({ ...row, studentId: child, routeId: other, eventTimestamp: 'irrelevant' }), row);
  assert.ok(exactTransportTripDay(memberTransportTrips.parse([row]), '2024-02-28'));
  assert.ok(!exactTransportTripDay(memberTransportTrips.parse([row]), '2024-02-29'));
  assert.ok(!privateTransportTrip.safeParse({ ...row, scheduledTime: '24:01' }).success);
  assert.ok(!privateTransportTrip.safeParse({ ...row, state: 'READY' }).success);
  assert.ok(!memberTransportTrips.safeParse(Array.from({ length: 101 }, () => row)).success);
});
test('adjacent trips use civil days within the authoritative school window', () => {
  const window = memberTripWindow.parse({ schoolToday: '2024-03-02', earliestDay: '2024-01-31', timezone: 'Asia/Kolkata' });
  assert.deepEqual(adjacentMemberTripDays(window,'2024-02-29'),{previous:'2024-02-28',next:'2024-03-01'});
  assert.deepEqual(adjacentMemberTripDays(window,'2024-01-31'),{previous:null,next:'2024-02-01'});
  assert.deepEqual(adjacentMemberTripDays(window,'2024-03-02'),{previous:'2024-03-01',next:null});
  for(const day of ['2024-02-30','2024-03-03','2024-01-30',''])
    assert.deepEqual(adjacentMemberTripDays(window,day),{previous:null,next:null});
});

test('opaque history scopes reject raw IDs and cannot be replayed as a different school, account, or feature', async () => {
  const key = Buffer.alloc(32, 193), token = 'local synthetic account';
  const ticket = await sealTransportTripSelection(key, token, school, { kind: 'child', studentId: child, after: other });
  assert.ok(!ticket.includes(child) && !ticket.includes(other));
  assert.deepEqual(await openTransportTripSelection(key, ticket, token, school), { kind: 'child', studentId: child, after: other });
  assert.equal(await openTransportTripSelection(key, ticket, token + 'x', school), null);
  assert.equal(await openTransportTripSelection(key, ticket, token, other), null);
  const stopTicket = await sealTransportSelection(key, token, school, { kind: 'child', studentId: child });
  assert.equal(await openTransportTripSelection(key, stopTicket, token, school), null);
  assert.ok(!memberTransportTripQuery.safeParse({ day: '2024-02-28' }).success);
  assert.ok(!memberTransportTripQuery.safeParse({ view: 'children', child, day: '2024-02-28' }).success);
  assert.ok(memberTransportTripQuery.safeParse({ view: 'children', selection: ticket, day: '2024-02-28' }).success);
});

test('an explicit own trip date only confirms records or an empty day after a fresh audience check', async () => {
  const external = createRequire(import.meta.url);
  const load = <T>(file: string, dependencies: Record<string, unknown>) => {
    const filename = new URL(file, import.meta.url);
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(filename, 'utf8'), {
      fileName: filename.pathname, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022 },
    });
    assert.deepEqual(diagnostics, []);
    const exports = {} as T;
    compileFunction(outputText, ['require', 'exports'])((name: string) => {
      assert.ok(Object.hasOwn(dependencies, name), 'Unexpected import: ' + name);
      return dependencies[name];
    }, exports);
    return exports;
  };
  class ApiError extends Error {
    readonly status: number;
    constructor(status: number) { super('Synthetic API failure'); this.status = status; }
  }
  const navigation = {
    notFound: () => { throw new Error('fixture-not-found'); },
    redirect: (path: string) => { throw new Error('fixture-redirect ' + path); },
  };
  const token = 'synthetic own learner session';
  const prefix = '../../../../../lib/';
  const day = row.serviceOn;
  const records: TransportTripResult = { kind: 'records', rows: memberTransportTrips.parse([row]) };
  const empty: TransportTripResult = { kind: 'records', rows: [] };
  const unavailable: TransportTripResult = { kind: 'unavailable' };
  type Scenario = { result: TransportTripResult; ownerStatus?: number; enabled?: boolean;
    capabilityStatus?: number; expectText?: RegExp; expectedError?: RegExp };
  const cases: Scenario[] = [
    { result: records, expectText: /Old recorded stop/ },
    { result: empty, expectText: /No recorded trips were found for this date/ },
    { result: records, ownerStatus: 404, expectedError: /fixture-not-found/ },
    { result: empty, ownerStatus: 403, expectedError: /fixture-not-found/ },
    { result: records, ownerStatus: 401, expectedError: /fixture-redirect \/workspace/ },
    { result: records, enabled: false, expectedError: /fixture-not-found/ },
    { result: records, capabilityStatus: 503, expectText: /Trip history is unavailable/ },
    { result: empty, ownerStatus: 504, expectText: /Trip history is unavailable/ },
    { result: unavailable, expectText: /Trip history is unavailable/ },
  ];
  for (const scenario of cases) {
    const calls: unknown[][] = [];
    const auth = { key: () => assert.fail('Own view needs no selection key'), sessionToken: async () => token };
    const api = { ApiError, memberships: async (t: string) => {
      calls.push(['membership', t]); return [{ id: school, displayName: 'Synthetic school' }];
    } };
    const academic = load('../lib/academic-view.ts', {
      'server-only': {}, 'next/navigation': navigation, './api': api, './auth': auth, './contracts': { schoolIdSchema },
    });
    const started = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
    let final = false;
    const { default: Page } = load<{ default: (x: { params: Promise<{ schoolId: string }>;
      searchParams: Promise<{ view: string; day: string }> }) => Promise<ReactNode> }>(
      '../app/workspace/[schoolId]/my-transport/trips/page.tsx', {
        'next/navigation': navigation, 'react/jsx-runtime': external('react/jsx-runtime'),
        [prefix + 'academic-view']: academic, [prefix + 'api']: api, [prefix + 'auth']: auth,
        [prefix + 'calendar-event-contracts']: { calendarDay }, [prefix + 'guardian-contracts']: { CHILD_PAGE_SIZE },
        [prefix + 'guardian-api']: { linkedChildren: () => assert.fail('Own view must not read a guardian roster') },
        [prefix + 'member-transport-api']: { memberTransportEnabled: async (t: string, s: string) => {
          calls.push(['capability', t, s]);
          if (final && scenario.capabilityStatus) throw new ApiError(scenario.capabilityStatus);
          return !final || scenario.enabled !== false;
        } },
        [prefix + 'member-transport-contracts']: { memberTransportUrl },
        [prefix + 'member-transport-ticket']: { sealTransportSelection },
        [prefix + 'member-transport-trip-api']: {
          readMemberTripWindow: async (t: string, s: string) => {
            calls.push(['window', t, s]);
            return memberTripWindow.parse({ schoolToday: '2024-03-02', earliestDay: '2024-01-31', timezone: 'Asia/Kolkata' });
          },
          readMemberTransportTrips: async (t: string, s: string, d: string, selected?: string) => {
            calls.push(['trips', t, s, d, selected]); started.resolve();
            await release.promise;
            return scenario.result;
          },
        },
        [prefix + 'member-transport-trip-contracts']: { adjacentMemberTripDays, MEMBER_TRIP_LIMIT, memberTransportTripQuery, memberTransportTripUrl, withinMemberTripWindow },
        [prefix + 'member-transport-trip-ticket']: { openTransportTripSelection, sealTransportTripSelection },
        [prefix + 'student-homework-api']: { ownStudent: async (t: string, s: string) => {
          calls.push(['own', t, s]);
          if (final && scenario.ownerStatus) throw new ApiError(scenario.ownerStatus);
          return { displayName: 'Synthetic learner' };
        } },
        '../../homework/frame': { HomeworkFrame: ({ children }: { children: ReactNode }) => createElement('main', null, children) },
        '../../my-report-cards/print-controls': { RevalidatePrivatePage: () => null }, './trips.module.css': {},
      });
    const rendered = Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve({ view: 'self', day }) });
    const reached = await Promise.race([started.promise.then(() => true), rendered.then(() => false)]);
    final = true;
    release.resolve();
    assert.equal(reached, true);
    if (scenario.expectedError) await assert.rejects(rendered, scenario.expectedError);
    else {
      const html = renderToStaticMarkup(await rendered);
      assert.match(html, scenario.expectText!);
      if (scenario.result.kind === 'unavailable' || scenario.capabilityStatus || scenario.ownerStatus) {
        assert.doesNotMatch(html, /Old recorded stop|No recorded trips were found/);
        assert.ok(html.includes('name="view" value="self"') && html.includes('value="' + day + '"'));
        assert.doesNotMatch(html,/Adjacent recorded trip dates/);
      } else {
        assert.match(html,/Adjacent recorded trip dates/);
        for(const day of ['2024-02-27','2024-02-29'])
          assert.ok(html.includes('href="'+memberTransportTripUrl(school,'self',undefined,day).replaceAll('&','&amp;')+'"'));
      }
    }
    assert.deepEqual(calls, [
      ['membership', token], ['capability', token, school], ['own', token, school], ['window', token, school],
      ['trips', token, school, day, undefined],
      ...(scenario.result.kind === 'records' ? [
        ['capability', token, school],
        ...(scenario.capabilityStatus || scenario.enabled === false ? [] : [['own', token, school]]),
      ] : []),
    ]);
  }
});
