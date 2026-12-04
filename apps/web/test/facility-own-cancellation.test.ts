import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { ownCancellationPath, readOwnCancellationPrivateJson, recordedOwnCancellation } from '../lib/facility-own-cancellation.ts';

const [school, category, facility, reservation, peer] = Array.from({ length: 5 }, (_, i) =>
  'f1000000-0000-4000-8000-00000000000' + (i + 1));
const row = { id: reservation, state: 'CANCELLED', revision: 1 };
const wire = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
  Response.json(body, { status, headers: { 'Cache-Control': 'no-store', ...extra } });

test('only an exact owner cancellation path is usable', () => {
  assert.equal(ownCancellationPath({ school, category, facility, reservation }),
    '/api/v1/schools/' + school + '/facilities/categories/' + category + '/items/' + facility + '/reservations/' + reservation + '/own-cancellation');
  assert.throws(() => ownCancellationPath({ school, category, facility, reservation: reservation + '/..' }));
});

test('only a complete exact terminal row records cancelled, including after neutral retry', async () => {
  for (const denial of [
    wire(row, 206), wire(row, 200, { 'content-range': 'bytes 0-15/128' }),
    wire(row, 200, { 'cache-control': 'max-age=30' }), wire(row, 200, { 'content-type': 'text/plain' }),
    wire({ ...row, id: peer }), wire({ ...row, state: 'BOOKED', revision: 0 }), wire({ ...row, revision: 0 }),
    wire({ ...row, owner: 'must not be copied' }), wire({ ...row, internal: 'x'.repeat(1024) }),
    new Response(null, { status: 404 }), new Response(null, { status: 403 }), new Response(null, { status: 401 }),
    new Response('{not json', { headers: { 'cache-control': 'no-store', 'content-type': 'application/json' } }),
  ]) assert.equal(await recordedOwnCancellation(denial, reservation), false);
  assert.equal(await recordedOwnCancellation(wire(row), reservation), true);
});
test('a Book capability is only available from a whole private JSON response', async () => {
  const capable = { canBook: true };
  for (const denial of [
    wire(capable, 206), wire(capable, 200, { 'Content-Range': 'bytes 0-15/128' }),
    wire(capable, 200, { 'Cache-Control': 'max-age=20' }), wire(capable, 200, { 'Content-Type': 'text/plain' }),
    new Response(null, { status: 404 }),
    new Response(new ReadableStream({ start(controller) { controller.error(new TypeError('offline')); } }),
      { headers: { 'Cache-Control': 'no-store', 'Content-Type': 'application/json' } }),
  ]) assert.equal(await readOwnCancellationPrivateJson(denial), null);
  assert.deepEqual(await readOwnCancellationPrivateJson(wire(capable)), capable);
  assert.deepEqual(await readOwnCancellationPrivateJson(wire({ canBook: false })), { canBook: false });
});
