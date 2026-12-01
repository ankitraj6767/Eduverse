import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import type { ReactNode } from 'react';
import ts from 'typescript';
import { openMemberRecognition, sealMemberRecognition } from '../lib/member-recognition-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '5eae2b31-db45-431f-b3f4-' + String(n).padStart(12, '0');
const school = id(1), child = id(2), key = new Uint8Array(32).fill(77);
const origin = 'http://127.0.0.1:8080', session = 'synthetic-linked-recognition-parent';
const base = '/workspace/' + school + '/my-recognition', member = '/api/v1/me/schools';
const api = '/api/v1/schools/' + school, caps = api + '/my-recognition/capabilities', roster = api + '/my-children';
const exact = api + '/my-recognition/children/' + child;
const denied = new Error('Synthetic private refusal');
const records = ['2026-11-01', '2026-11-17'].map((recordedOn, i) => ({
  id: id(i + 3), kind: 'ARTS', title: 'Fictional music honour', recordedOn, releasedOn: '2026-11-28',
}));

function fixture() {
  const calls: string[] = [], cache = new Map<string, Record<string, unknown>>();
  let activeLink = true, detailStatus = 200, detailTimeout = false, wrongRecord = false;
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + session);
    calls.push(url.pathname + url.search);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'fictional', displayName: 'Fictional school' }]);
    if (url.pathname === caps) return Response.json({ canReadSelf: false, canReadLinkedChildren: true });
    if (url.pathname === roster) return Response.json(activeLink ? [{ studentId: child, displayName: 'Private synthetic learner' }] : []);
    if (url.pathname === exact) {
      const after = url.searchParams.get('after');
      return Response.json(records.filter(({ id }) => !after || id > after));
    }
    assert.equal(url.pathname, exact + '/' + records[1]!.id);
    if (detailTimeout) throw new DOMException('Synthetic wait expired', 'TimeoutError');
    return detailStatus === 200 ? Response.json(records[wrongRecord ? 0 : 1]) : new Response(null, { status: detailStatus });
  };
  function load(file: string): Record<string, unknown> {
    const previous = cache.get(file);
    if (previous) return previous;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })((name: string) => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw denied; } };
      if (name === 'next/link') return ({ children }: { children?: ReactNode }) => children;
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => session, key: () => key };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    }, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/my-recognition/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-recognition/page');
  return { calls, unlink: () => { activeLink = false; }, withdraw: () => { detailStatus = 404; },
    setDetailStatus: (status: number) => { detailStatus = status; },
    timeOutDetail: () => { detailTimeout = true; },
    returnWrongRecord: () => { wrongRecord = true; },
    async render(selection: string) {
      return renderToStaticMarkup(await Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve({ selection }) }));
    } };
}
const owner = { kind: 'child', child } as const;

test('family can distinguish individually recorded honours with identical titles, types and release dates without opening each one', async () => {
  const f = fixture();
  const selection = await sealMemberRecognition(key, session, school, { kind: 'list', owner });
  const listing = await f.render(selection);
  const rows = [...listing.matchAll(/<li>(.*?)<\/li>/g)];
  assert.equal(rows.length, 2);
  assert.doesNotMatch(listing, /Private synthetic learner/);
  const destinations = [];
  for (const [i, row] of rows.entries()) {
    const [, contents] = row;
    const match = contents!.match(/<a href="([^"]+)" aria-describedby="([^"]+)">Fictional music honour<\/a>/);
    assert.ok(match, 'The exact honour link describes its recorded and release dates');
    assert.match(contents!, new RegExp('<p id="' + match[2] + '">Arts · Recorded <time dateTime="' + records[i]!.recordedOn +
      '">' + records[i]!.recordedOn + '</time> · Released <time dateTime="2026-11-28">2026-11-28</time></p>'));
    assert.equal([...listing.matchAll(new RegExp('id="' + match[2] + '"', 'g'))].length, 1);
    const target = new URL(match[1]!, origin);
    assert.equal(target.origin + target.pathname, origin + base);
    assert.deepEqual([...target.searchParams.keys()], ['selection']);
    assert.ok(!target.search.includes(child) && !target.search.includes(records[i]!.id));
    const ticket = target.searchParams.get('selection')!;
    assert.deepEqual(await openMemberRecognition(key, session, school, ticket), { kind: 'detail', owner, record: records[i]!.id });
    destinations.push(ticket);
  }
  assert.deepEqual(f.calls.splice(0), [member, caps, roster + '?limit=25', exact + '?limit=25']);
  const selected = await f.render(destinations[1]!);
  assert.match(selected, /<dt>Recorded on<\/dt><dd><time dateTime="2026-11-17">2026-11-17/);
  assert.doesNotMatch(selected, /2026-11-01|Private synthetic learner/);
  assert.deepEqual(f.calls.splice(0), [member, caps, roster + '?limit=25', exact + '/' + records[1]!.id]);
  f.withdraw();
  await assert.rejects(f.render(destinations[1]!), denied);
  assert.deepEqual(f.calls.splice(0), [member, caps, roster + '?limit=25', exact + '/' + records[1]!.id]);
  f.unlink();
  await assert.rejects(f.render(destinations[1]!), denied);
  assert.deepEqual(f.calls, [member, caps, roster + '?limit=25']);
});


function follow(html: string, label: string) {
  const match = [...html.matchAll(/<a (?:[^>]+ )?href="([^"]+)">([^<]+)<[/]a>/g)].find(([, , text]) => text === label);
  assert.ok(match, label);
  const link = new URL(match[1]!, origin);
  assert.equal(link.origin + link.pathname, origin + base);
  assert.deepEqual([...link.searchParams.keys()], ['selection']);
  return link.searchParams.get('selection')!;
}

test('a temporary exact honour read preserves the original selection and same authorized paginated list without showing the record', async () => {
  const f = fixture();
  const listAfter = records[0]!.id;
  const selected = records[1]!.id;
  const list = await sealMemberRecognition(key, session, school, { kind: 'list', owner, after: listAfter });
  const html = await f.render(list);
  const link = html.match(/<a href="([^"]+)" aria-describedby="recognition-dates-0">Fictional music honour/);
  assert.ok(link);
  const selection = new URL(link[1]!, origin).searchParams.get('selection')!;
  assert.deepEqual(await openMemberRecognition(key, session, school, selection), { kind: 'detail', owner, record: selected, listAfter });
  const exactReads = [member, caps, roster + '?limit=25', exact + '/' + selected];
  const listReads = [member, caps, roster + '?limit=25', exact + '?limit=25&after=' + listAfter];
  assert.deepEqual(f.calls.splice(0), listReads);

  f.setDetailStatus(503);
  const unavailable = await f.render(selection);
  assert.match(unavailable, /Recognition details unavailable/);
  assert.doesNotMatch(unavailable, /Fictional music honour|Private synthetic learner|2026-11-17|No recognition is released/);
  assert.ok(!unavailable.includes(child) && !unavailable.includes(selected) && !unavailable.includes(listAfter));
  assert.equal(follow(unavailable, 'Check this recognition again'), selection);
  assert.deepEqual(f.calls.splice(0), exactReads);

  const back = follow(unavailable, 'Back to released recognition');
  assert.deepEqual(await openMemberRecognition(key, session, school, back), { kind: 'list', owner, after: listAfter });
  assert.match(await f.render(back), /Fictional music honour/);
  assert.deepEqual(f.calls.splice(0), listReads);

  f.setDetailStatus(200);
  const rechecked = await f.render(follow(unavailable, 'Check this recognition again'));
  assert.match(rechecked, /Fictional music honour/);
  assert.doesNotMatch(rechecked, /Recognition details unavailable|Private synthetic learner/);
  assert.deepEqual(f.calls.splice(0), exactReads);

  f.unlink();
  await assert.rejects(f.render(follow(unavailable, 'Check this recognition again')), denied);
  assert.deepEqual(f.calls.splice(0), exactReads.slice(0, 3));
});

test('an exact TimeoutError is temporary; denial, withdrawal and a mismatched record are not', async () => {
  const selection = await sealMemberRecognition(key, session, school, { kind: 'detail', owner, record: records[1]!.id });
  for (const status of [401, 403, 404]) {
    const f = fixture();
    f.setDetailStatus(status);
    await assert.rejects(f.render(selection), denied);
  }
  const bad = fixture();
  bad.returnWrongRecord();
  await assert.rejects(bad.render(selection), /Unexpected released recognition record/);
  const slow = fixture();
  slow.timeOutDetail();
  assert.match(await slow.render(selection), /Recognition details unavailable/);
  assert.deepEqual(slow.calls, [member, caps, roster + '?limit=25', exact + '/' + records[1]!.id]);
});
