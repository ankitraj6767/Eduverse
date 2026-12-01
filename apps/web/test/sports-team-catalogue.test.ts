import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { Children, createElement, isValidElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as jose from 'jose';
import * as zod from 'zod';
import * as crypto from 'node:crypto';
import * as contracts from '../lib/contracts.ts';
import type * as SportsApi from '../lib/sports-team-api';
import type * as SportsActions from '../app/workspace/[schoolId]/sports-teams/actions';

const external = createRequire(import.meta.url);
function load<T>(path: string, dependencies: Record<string, unknown>, injected: Record<string, unknown> = {}): T {
  const source = new URL(path, import.meta.url);
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports', ...Object.keys(injected)])((name: string) => {
    assert.ok(Object.hasOwn(dependencies, name), 'Unexpected dependency: ' + name);
    return dependencies[name];
  }, exports, ...Object.values(injected));
  return exports;
}

const schoolId = '8eca3aac-9850-4a0f-a905-623427775c4c';
const otherSchool = '8eca3aac-9850-4a0f-a905-623427775c4d';
const id = (index: number) => '81000000-9850-4a0f-a905-' + String(index).padStart(12, '0');
const token = 'synthetic-session';
const authorities = ['sports.teams.read', 'sports.teams.manage'];
const endpoint = '/api/v1/schools/' + schoolId + '/sports/teams';
const memberPath = '/api/v1/me/schools';
const root = '../app/workspace/[schoolId]/sports-teams/';
const origin = 'https://eduverse.example';
type Query = Record<string, string | string[] | undefined>;
function fixture() {
  const settings = {
    grants: authorities.slice(), memberSchool: schoolId, token: token as string | undefined, origin,
    responseCode: 200, postCode: 201, postRevision: 0,
    payload: undefined as unknown,
    exception: undefined as DOMException | undefined,
  };
  const data = Array.from({ length: 26 }, (_, i) => ({
    id: id(i + 1), code: 'TEAM-' + (i + 1), label: 'Synthetic team ' + (i + 1), revision: 0,
  }));
  const calls: { method: string; path: string; body?: unknown }[] = [];
  const api = load<typeof import('../lib/api')>('../lib/api.ts', {
    'server-only': {}, zod, './member-contracts': {}, './attendance-contracts': {}, './contracts': contracts,
  }, {
    fetch: async (url: URL, init: RequestInit) => {
      assert.ok(url.origin === 'http://localhost:8080', 'local API origin only');
      assert.equal(init.cache, 'no-store');
      assert.equal(init.redirect, 'error');
      assert.equal(new Headers(init.headers).get('authorization'), 'Bearer ' + settings.token);
      const method = init.method ?? 'GET';
      calls.push({ method, path: url.pathname + url.search,
        ...(init.body && { body: JSON.parse(String(init.body)) }) });
      if (url.pathname === memberPath) return Response.json([{
        id: settings.memberSchool, slug: 'synthetic-school', displayName: 'Synthetic School', permissions: settings.grants,
      }]);
      assert.equal(url.pathname, endpoint);
      if (method === 'POST') return Response.json({ id: id(27), revision: settings.postRevision }, { status: settings.postCode });
      if (settings.exception) throw settings.exception;
      const after = url.searchParams.get('after');
      const limit = Number(url.searchParams.get('limit'));
      assert.ok([1, 25].includes(limit));
      return Response.json(settings.payload ?? data.filter((team) => !after || team.id > after).slice(0, limit),
        { status: settings.responseCode });
    },
    process: { env: {} },
  });
  const auth = {
    sessionToken: async () => settings.token, appOrigin: () => origin, key: () => Buffer.alloc(32, 123),
  };
  const nav = {
    notFound: () => { throw new Error('fixture-not-found'); },
    redirect: (where: string) => { throw new Error('fixture-redirect ' + where); },
  };
  const academic = load('../lib/academic-view.ts', {
    'server-only': {}, './api': api, './auth': auth, './contracts': contracts, 'next/navigation': nav,
  });
  const sports = load<typeof SportsApi>('../lib/sports-team-api.ts', {
    'server-only': {}, 'node:crypto': crypto, zod, jose, './api': api,
  });
  const actions = load<typeof SportsActions>(root + 'actions.ts', {
    'next/headers': { headers: async () => new Headers({ origin: settings.origin }) }, zod,
    '../../../../lib/api': api, '../../../../lib/auth': auth, '../../../../lib/sports-team-api': sports,
  });
  const form = load(root + 'team-form.tsx', {
    'react/jsx-runtime': external('react/jsx-runtime'), react: external('react'), './actions': actions,
  });
  const { default: Page } = load<{ default: (input: {
    params: Promise<{ schoolId: string }>; searchParams: Promise<Query>;
  }) => Promise<ReactNode> }>(root + 'page.tsx', {
    'next/navigation': nav, 'react/jsx-runtime': external('react/jsx-runtime'),
    '../../../../lib/academic-view': academic, '../../../../lib/sports-team-api': sports,
    '../homework/frame': { HomeworkFrame: ({ children }: { children: ReactNode }) => createElement('main', null, children) },
    '../my-report-cards/print-controls': { RevalidatePrivatePage: () => null }, './team-form': form,
  });
  return {
    calls, settings, actions, sports, data, page: async (query: Query = {}, school = schoolId) =>
      renderToStaticMarkup(await Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) })),
  };
}

test('signed staff list fetches 24 + 1 in opaque id order and never renders the lookahead', async () => {
  const f = fixture();
  f.settings.grants = [authorities[0]];
  const page = await f.page();
  assert.match(page, /Synthetic team 24</);
  assert.doesNotMatch(page, /Synthetic team 25<|Review team|Register a sports team/);
  const next = page.match(/href="([^"]+)">Next page/)?.[1];
  assert.equal(next, '/workspace/' + schoolId + '/sports-teams?after=' + id(24));
  assert.deepEqual(f.calls.map(({ path }) => path), [memberPath, endpoint + '?limit=25']);
  const last = await f.page({ after: id(24) });
  assert.match(last, /Synthetic team 25</);
  assert.match(last, /Synthetic team 26</);
  assert.doesNotMatch(last, />Next page|Synthetic team 24</);
  assert.equal(f.calls.at(-1)?.path, endpoint + '?limit=25&after=' + id(24));
});

test('no sports link or read without a reader grant and effective school feature', async () => {
  const f = fixture();
  f.settings.grants = [authorities[1]];
  assert.equal(await f.sports.sportsTeamsAvailable(token, schoolId, f.settings.grants), false);
  await assert.rejects(f.page(), /fixture-not-found/);
  assert.deepEqual(f.calls.map(({ path }) => path), [memberPath]);
  f.settings.grants = authorities;
  f.settings.responseCode = 404;
  assert.equal(await f.sports.sportsTeamsAvailable(token, schoolId, f.settings.grants), false);
  assert.equal(f.calls.at(-1)?.path, endpoint + '?limit=1');
  await assert.rejects(f.page(), /fixture-not-found/);
  f.settings.responseCode = 200;
  assert.equal(await f.sports.sportsTeamsAvailable(token, schoolId, f.settings.grants), true);
  f.settings.memberSchool = otherSchool;
  await assert.rejects(f.page(), /fixture-not-found/);
  assert.equal(f.calls.at(-1)?.path, memberPath);
  f.settings.token = undefined;
  await assert.rejects(f.page(), /fixture-redirect \/workspace/);
});

test('list outage retains only same-page retry; incomplete, nonexclusive and malformed pages are never accepted', async () => {
  const f = fixture();
  for (const code of [502, 503, 504]) {
    f.settings.responseCode = code;
    const page = await f.page({ after: id(4) });
    assert.match(page, /temporarily unavailable/);
    assert.match(page, new RegExp('sports-teams\\?after=' + id(4) + '">Check this page again'));
    assert.doesNotMatch(page, /Synthetic team|No teams|Register a sports team|Next page/);
  }
  f.settings.responseCode = 200;
  f.settings.exception = new DOMException('synthetic', 'TimeoutError');
  assert.match(await f.page(), /temporarily unavailable/);
  f.settings.exception = undefined;
  await assert.rejects(f.page({ after: [id(1), id(2)] }), /fixture-not-found/);
  f.settings.responseCode = 206;
  await assert.rejects(f.page(), /Unexpected sports team collection/);
  f.settings.responseCode = 200;
  f.settings.payload = [f.data[3]];
  await assert.rejects(f.page({ after: id(4) }), /Unexpected sports team order/);
  f.settings.payload = [f.data[5], f.data[5]];
  await assert.rejects(f.page({ after: id(4) }), /Unexpected sports team order/);
});

test('actual action reviews first, then sends only the two reviewed fields after fresh scope checks', async () => {
  const f = fixture();
  assert.match(await f.page(), /Review team/);
  const review = await f.actions.prepareSportsTeam({ school: schoolId, team: { code: ' team-a ', label: ' Cafe\u0301 Team ' } });
  assert.equal(review.kind, 'review');
  assert.deepEqual(review.team, { code: 'TEAM-A', label: 'Café Team' });
  assert.ok(!review.ticket.includes('TEAM-A'));
  assert.equal(f.calls.some(({ method }) => method === 'POST'), false);
  const confirmation = { school: schoolId, ticket: review.ticket, confirmed: true };
  assert.equal((await f.actions.confirmSportsTeam({ ...confirmation, confirmed: false })).kind, 'stop');
  assert.equal((await f.actions.confirmSportsTeam({ ...confirmation, school: otherSchool })).kind, 'stop');
  f.settings.token = 'new-synthetic-session';
  assert.equal((await f.actions.confirmSportsTeam(confirmation)).kind, 'stop');
  f.settings.token = token;
  f.settings.origin = 'https://different.example';
  assert.equal((await f.actions.confirmSportsTeam(confirmation)).kind, 'stop');
  f.settings.origin = origin;
  f.settings.grants = [authorities[0]];
  assert.equal((await f.actions.confirmSportsTeam(confirmation)).kind, 'stop');
  f.settings.grants = authorities;
  f.settings.responseCode = 404;
  assert.equal((await f.actions.confirmSportsTeam(confirmation)).kind, 'stop');
  assert.equal(f.calls.some(({ method }) => method === 'POST'), false);
  f.settings.responseCode = 200;
  assert.deepEqual(await f.actions.confirmSportsTeam(confirmation), { kind: 'created' });
  assert.deepEqual(f.calls.slice(-3), [
    { method: 'GET', path: memberPath },
    { method: 'GET', path: endpoint + '?limit=1' },
    { method: 'POST', path: endpoint, body: { code: 'TEAM-A', label: 'Café Team' } },
  ]);
});
test('an ambiguous creation response does not imply success or produce an automatic second POST', async () => {
  for (const [status, revision] of [[200, 0], [202, 0], [503, 0], [201, 1]]) {
    const f = fixture();
    const review = await f.actions.prepareSportsTeam({ school: schoolId, team: { code: 'TEAM-A', label: 'Synthetic team' } });
    assert.equal(review.kind, 'review');
    f.settings.postCode = status;
    f.settings.postRevision = revision;
    const result = await f.actions.confirmSportsTeam({ school: schoolId, ticket: review.ticket, confirmed: true });
    assert.equal(result.kind, 'stop');
    assert.match(result.message, /could not verify whether the team was created/);
    assert.equal(f.calls.filter(({ method }) => method === 'POST').length, 1);
  }
});

test('the real confirmation form consumes its submit control and shows only the catalogue link on uncertainty', async () => {
  const f = fixture();
  const review = await f.actions.prepareSportsTeam({ school: schoolId, team: { code: 'TEAM-A', label: 'Synthetic team' } });
  assert.equal(review.kind, 'review');
  f.settings.postCode = 503;
  const state: unknown[] = ['', '', review, undefined, true];
  const refs: { current: unknown }[] = [];
  let si = 0, ri = 0;
  let request: Promise<void> | undefined;
  const { SportsTeamForm } = load<{ SportsTeamForm: (props: { school: string; list: string }) => ReactNode }>(
    root + 'team-form.tsx', {
      'react/jsx-runtime': external('react/jsx-runtime'),
      './actions': f.actions,
      react: {
        useSyncExternalStore: () => true,
        useEffect: () => {},
        useRef: (initial: unknown) => { const i = ri++; return refs[i] ?? (refs[i] = { current: initial }); },
        useState: () => { const i = si++; return [state[i], (value: unknown) => { state[i] = value; }]; },
        useTransition: () => [false, (run: () => Promise<void>) => { request = run(); }],
      },
    });
  const list = '/workspace/' + schoolId + '/sports-teams';
  function findSubmit(node: ReactNode): ((event: { preventDefault: () => void }) => void) | undefined {
    if (!isValidElement<{ children?: ReactNode; onSubmit?: (event: { preventDefault: () => void }) => void }>(node)) return;
    if (node.type === 'form') return node.props.onSubmit;
    return Children.toArray(node.props.children).map(findSubmit).find(Boolean);
  }
  const submit = findSubmit(SportsTeamForm({ school: schoolId, list }));
  assert.ok(submit);
  const event = { preventDefault: () => {} };
  submit(event);
  submit(event);
  await request;
  submit(event);
  assert.equal(f.calls.filter(({ method }) => method === 'POST').length, 1);
  si = 0; ri = 0;
  const terminal = SportsTeamForm({ school: schoolId, list });
  assert.equal(findSubmit(terminal), undefined);
  const html = renderToStaticMarkup(terminal);
  assert.match(html, /could not verify whether the team was created/);
  assert.match(html, />Check team catalogue<\/a>/);
  assert.doesNotMatch(html, /Create sports team|Retry/);
});
