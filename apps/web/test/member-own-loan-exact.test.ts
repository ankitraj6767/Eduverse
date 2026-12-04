import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { isMemberOwnLoanCursor, memberOwnLoanPointPath, readMemberOwnLoanPoint } from '../lib/member-own-loan-exact.ts';

const school = 'a9450000-0000-4000-8000-000000000001';
const cursor = '78f319f7-0dc6-4608-adab-090000000001';
const neighbor = '78f319f7-0dc6-4608-adab-090000000002';
const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const wire = { cursor, title: 'Synthetic € title', author: null, issuedOn: '2028-02-26', dueOn: '2028-03-03', returnedOn: null };
const reply = (value:unknown) => new Response(JSON.stringify(value), {headers});

test('own lookup uses only the exact native raw UUID point with no list or child search', () => {
  assert.equal(memberOwnLoanPointPath(school,cursor), '/api/v1/schools/'+school+'/my-library/loans/'+cursor);
  for (const invalid of ['', cursor.toUpperCase(), cursor + '\n', cursor + '/children', cursor.slice(1), '../' + cursor]) {
    assert.equal(isMemberOwnLoanCursor(invalid), false);
    assert.equal(memberOwnLoanPointPath(school,invalid), null);
    assert.equal(memberOwnLoanPointPath(invalid,cursor), null);
  }
});

test('exact native wire shape preserves unknown return versus one recorded day without accepting neighbors or extra fields', async () => {
  const open = await readMemberOwnLoanPoint(reply(wire),cursor);
  assert.deepEqual(open,wire);
  const returned = {...wire,returnedOn:'2028-02-29'};
  assert.deepEqual(await readMemberOwnLoanPoint(reply(returned),cursor),returned);
  const {returnedOn, ...missing} = wire;
  assert.equal(returnedOn,null);
  for (const wrong of [[returned],[],{...returned,cursor:neighbor},missing,{...returned,borrower:'private'},
      {...returned,accessionCode:'private'},{...returned,studentId:neighbor},{...returned,author:undefined}]) {
    await assert.rejects(() => readMemberOwnLoanPoint(reply(wrong),cursor));
  }
});

test('point consumption requires 200, private no-store, whole bounded JSON, and valid multibyte UTF-8', async () => {
  const data = JSON.stringify(wire), bytes = new TextEncoder().encode(data);
  const euro = bytes.indexOf(0xe2);
  assert.ok(euro>=0);
  const parts = new ReadableStream<Uint8Array>({ start(c) {
    c.enqueue(bytes.slice(0, euro + 1)); c.enqueue(bytes.slice(euro + 1)); c.close();
  } });
  assert.deepEqual(await readMemberOwnLoanPoint(new Response(parts, { headers }),cursor), wire);
  for (const response of [
    new Response(data, { status: 206, headers }),
    new Response(data, { headers: { ...headers, 'content-range': 'bytes 0-99/120' } }),
    new Response(data, { headers: { ...headers, 'cache-control': 'public' } }),
    new Response(data, { headers: { 'content-type': 'application/json' } }),
    new Response(data, { headers: { ...headers, 'content-type': 'application/json-patch+json' } }),
    new Response(null, { headers }),
    new Response('{', { headers }),
    new Response(new Uint8Array([0xff]), { headers }),
  ]) await assert.rejects(() => readMemberOwnLoanPoint(response,cursor));
  let cancelled = false;
  const oversized = new ReadableStream<Uint8Array>({ start(c) {
    c.enqueue(new Uint8Array(4097).fill(32));
  }, cancel() { cancelled = true; } });
  await assert.rejects(() => readMemberOwnLoanPoint(new Response(oversized, { headers }),cursor));
  assert.equal(cancelled, true);
});
