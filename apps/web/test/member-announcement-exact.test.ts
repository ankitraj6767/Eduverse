import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/member-announcement-contracts.ts';
import { openAnnouncementSelection, sealAnnouncementSelection } from '../lib/member-announcement-ticket.ts';

const id = (n: number) => 'ec63adc5-32bc-4eee-a879-' + String(n).padStart(12, '0');
const school = id(1), child = id(2), cursor = id(5), schoolPath = '/api/v1/schools/' + school + '/my-announcements';
const row = contracts.memberAnnouncement.parse({
  cursor, audience: 'CLASS', publishedAt: '2026-12-01T07:00:00Z', title: 'Exact synthetic announcement', body: 'One plain-text update.',
});
const auth = 'synthetic-current-recipient-session';

test('exact recipient selection retains child and page only in a sealed session-bound token', async () => {
  const key = new Uint8Array(32).fill(33);
  const selection = { kind: 'notice' as const, cursor, audience: 'CLASS' as const,
    context: { kind: 'child' as const, child, childAfter: id(3), after: id(4) } };
  const seal = await sealAnnouncementSelection(key, auth, school, selection);
  const url = contracts.memberAnnouncementDetailUrl(school, seal);
  assert.match(url, /\/my-announcements\/notice\?selection=/);
  for (const value of [child, cursor, id(3), id(4), auth]) assert.ok(!url.includes(value));
  assert.deepEqual(await openAnnouncementSelection(key, seal, auth, school), selection);
  assert.equal(await openAnnouncementSelection(key, seal, 'unrelated', school), null);
  assert.equal(await openAnnouncementSelection(key, seal, auth, id(6)), null);
  assert.equal(contracts.memberAnnouncementDetailQuery.safeParse({ selection: seal, child }).success, false);
  assert.equal(contracts.memberAnnouncementDetailQuery.safeParse({ selection: [seal, seal] }).success, false);
  assert.equal(contracts.announcementSelection.safeParse({ ...selection, context: { ...selection.context, provider: 'email' } }).success, false);
});

test('exact list lower bound uses unsigned byte-order and is inclusive only for the exact row', () => {
  assert.equal(contracts.memberNoticeLowerBound(cursor), id(4));
  assert.equal(contracts.memberNoticeLowerBound('00000000-0000-0000-0000-000000000000'), null);
  assert.equal(contracts.memberNoticeLowerBound('00000000-0000-4000-8000-000000000000'), '00000000-0000-4000-7fff-ffffffffffff');
});

type Api = typeof import('../lib/member-announcement-api.ts');

function mockNoticeApi(readResponse: (...args: unknown[]) => Promise<Response>): Api {
  const file = new URL('../lib/member-announcement-api.ts', import.meta.url);
  const { outputText } = ts.transpileModule(readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 }, fileName: file.pathname,
  });
  const external = createRequire(import.meta.url);
  const api = {} as Api;
  compileFunction(outputText, ['require', 'exports'])((name: string) => {
    if (name === 'server-only') return {};
    if (name === './api') return { response: readResponse };
    if (name === './member-announcement-contracts') return contracts;
    return external(name);
  }, api);
  return api;
}

test('native member exact read cannot substitute another notice, audience, partial or replayed response', async () => {
  let result: Response;
  const calls: unknown[][] = [];
  const api = mockNoticeApi(async (...args) => { calls.push(args); return result; });
  const fetch = () => api.exactMemberAnnouncement(auth, school, { child, cursor, audience: 'CLASS' });
  result = Response.json([{ ...row, privateOfficer: 'never publish' }]);
  assert.deepEqual(await fetch(), row);
  assert.deepEqual(calls, [[schoolPath + '/children/' + child + '?limit=1&after=' + id(4), auth]]);
  result = Response.json([{ ...row, cursor: id(6), body: 'A different notice' }]);
  assert.equal(await fetch(), null);
  result = Response.json([{ ...row, audience: 'SCHOOL' }]);
  assert.equal(await fetch(), null);
  result = Response.json([]);
  assert.equal(await fetch(), null);
  result = Response.json([row], { status: 206 });
  await assert.rejects(fetch(), api.IncompleteMemberNotice);
  result = Response.json([row], { headers: { 'Content-Range': 'items 0-0/1' } });
  await assert.rejects(fetch(), api.IncompleteMemberNotice);
  result = Response.json([{ ...row, cursor: id(4) }]);
  await assert.rejects(fetch(), api.IncompleteMemberNotice);
  result = Response.json([row, row]);
  await assert.rejects(fetch());
});

test('an exact recipient notice requires a real JSON media type and a readable body', async () => {
  const cases = [
    ['HTML carrying JSON', () => new Response(JSON.stringify([row]), { headers: { 'Content-Type': 'text/html' } })],
    ['plain text carrying JSON', () => new Response(JSON.stringify([row]), { headers: { 'Content-Type': 'text/plain' } })],
    ['missing media type', () => new Response(new TextEncoder().encode(JSON.stringify([row])))],
    ['undecodable body', () => new Response(new ReadableStream({ start(controller) {
      controller.error(new TypeError('Synthetic truncated body'));
    } }), { headers: { 'Content-Type': 'application/json' } })],
    ['invalid JSON', () => new Response('[', { headers: { 'Content-Type': 'application/json' } })],
  ] as const;
  let result: Response;
  const calls: unknown[][] = [];
  const api = mockNoticeApi(async (...args) => { calls.push(args); return result; });
  const verify = () => api.exactMemberAnnouncement(auth, school, { child, cursor, audience: 'CLASS' });
  for (const [label, reply] of cases) {
    result = reply();
    await assert.rejects(verify(), api.IncompleteMemberNotice, label);
  }
  result = new Response(JSON.stringify([row]), { headers: { 'Content-Type': 'Application/JSON; charset=utf-8' } });
  assert.deepEqual(await verify(), row);
  assert.deepEqual(calls, Array.from({ length: cases.length + 1 },
    () => [schoolPath + '/children/' + child + '?limit=1&after=' + id(4), auth]));
});

test('notice and canteen recipient pages keep their approved document referrer policy', () => {
  for (const route of [
    'my-announcements/page.tsx',
    'my-announcements/notice/page.tsx',
    'my-canteen/page.tsx',
  ]) {
    const contents = readFileSync(new URL('../app/workspace/[schoolId]/' + route, import.meta.url), 'utf8');
    assert.match(contents, /<HomeworkFrame\b/);
    assert.match(contents, /referrer:\s*'same-origin'/);
    assert.doesNotMatch(contents, /referrer:\s*'no-referrer'/);
  }
});
