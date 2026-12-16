import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readLibraryCancellationReceipt } from '../lib/library-cancellation-wire.ts';

const receipt = { id: '1ded01ff-6fe7-443a-83ef-000000000001', revision: 1 };
const body = JSON.stringify(receipt);
const response = (status: number, headers: Record<string, string>) => new Response(body, { status, headers });

test('reads only a complete 200 JSON cancellation receipt without changing its identity or revision', async () => {
  for (const media of ['application/json', 'Application/JSON; charset=utf-8']) {
    assert.deepEqual(await readLibraryCancellationReceipt(response(200, { 'Content-Type': media })), receipt);
  }
});

test('rejects a receipt-shaped non-JSON or partial reply before consuming it', async () => {
  const json = { 'Content-Type': 'application/json' };
  for (const reply of [
    response(200, { 'Content-Type': 'text/plain' }), new Response(new TextEncoder().encode(body)),
    response(200, { 'Content-Type': 'application/json, text/plain' }),
    response(200, { ...json, 'Content-Range': 'bytes 0-10/100' }),
    response(206, json), response(201, json),
  ]) {
    await assert.rejects(readLibraryCancellationReceipt(reply), /Unexpected library cancellation receipt/);
  }
  await assert.rejects(readLibraryCancellationReceipt(new Response('{', { headers: json })), SyntaxError);
});
