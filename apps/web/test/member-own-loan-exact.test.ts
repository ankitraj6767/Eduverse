import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { exactMemberOwnLoan, isMemberOwnLoanCursor, memberOwnLoanQuery, readMemberOwnLoanJson } from '../lib/member-own-loan-exact.ts';

const cursor = '78f319f7-0dc6-4608-adab-090000000001';
const neighbor = '78f319f7-0dc6-4608-adab-090000000002';

test('native exact loan selection asks for one raw UUID after its predecessor', () => {
  assert.equal(memberOwnLoanQuery(cursor), 'limit=1&after=78f319f7-0dc6-4608-adab-090000000000');
  assert.equal(memberOwnLoanQuery('79000000-0000-0000-0000-000000000000'),
    'limit=1&after=78ffffff-ffff-ffff-ffff-ffffffffffff');
  assert.equal(memberOwnLoanQuery('00000000-0000-0000-0000-000000000000'), 'limit=1');
  assert.equal(memberOwnLoanQuery('ffffffff-ffff-ffff-ffff-ffffffffffff'),
    'limit=1&after=ffffffff-ffff-ffff-ffff-fffffffffffe');
  for (const invalid of ['', cursor.toUpperCase(), cursor + '\n', cursor + '/children', cursor.slice(1), '../' + cursor]) {
    assert.equal(isMemberOwnLoanCursor(invalid), false);
    assert.equal(memberOwnLoanQuery(invalid), null);
  }
});

test('an adjacent, empty, stale or ambiguous result is never substituted for the selected loan', () => {
  const matched = { cursor, returnedOn: '2026-11-01' };
  const next = { cursor: neighbor, returnedOn: null };
  assert.equal(exactMemberOwnLoan(cursor, [matched]), matched);
  assert.equal(exactMemberOwnLoan(cursor, [next]), null);
  assert.equal(exactMemberOwnLoan(cursor, []), null);
  assert.equal(exactMemberOwnLoan(cursor, [matched, next]), null);
  assert.equal(exactMemberOwnLoan(cursor, [matched, matched]), null);
  assert.equal(exactMemberOwnLoan(cursor.toUpperCase(), [matched]), null);
});

const json = { 'content-type': 'application/json; charset=utf-8' };

test('exact read requires complete bounded JSON and supports split multibyte titles', async () => {
  const bytes = new TextEncoder().encode('["€"]');
  const parts = new ReadableStream<Uint8Array>({ start(c) {
    c.enqueue(bytes.slice(0, 3)); c.enqueue(bytes.slice(3)); c.close();
  } });
  assert.deepEqual(await readMemberOwnLoanJson(new Response(parts, { headers: json })), ['€']);
  for (const response of [
    new Response('[]', { status: 206, headers: json }),
    new Response('[]', { headers: { ...json, 'content-range': 'bytes 0-1/2' } }),
    new Response('[]', { headers: { 'content-type': 'application/json-patch+json' } }),
    new Response(null, { headers: json }),
    new Response('[', { headers: json }),
    new Response(new Uint8Array([0xff]), { headers: json }),
  ]) await assert.rejects(() => readMemberOwnLoanJson(response));
  let cancelled = false;
  const oversized = new ReadableStream<Uint8Array>({ start(c) {
    c.enqueue(new Uint8Array(4097).fill(32));
  }, cancel() { cancelled = true; } });
  await assert.rejects(() => readMemberOwnLoanJson(new Response(oversized, { headers: json })));
  assert.equal(cancelled, true);
});
