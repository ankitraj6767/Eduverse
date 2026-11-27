import { test } from 'node:test';
import assert from 'node:assert/strict';
import { assetDraft, assetEvent, assetEventReceipt, assetQuery, assetRevisionInput, assetWriteReceipt, nextAssetStates, orderedAssetEvents } from '../lib/asset-register-contracts.ts';
import { openAssetRegister, sealAssetRegister } from '../lib/asset-register-ticket.ts';

const category = '25909dee-69e3-4a74-8111-000000000001';
const asset = '55ac7e20-f66b-4629-9a8e-000000000001';
const operationId = '911faf90-4458-47d1-8e98-000000000001';
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const otherSchool = '18fb5383-c059-4782-b33f-052a73d8f850';
const event = { id: operationId, assetRevision: 3, beforeState: 'AVAILABLE', afterState: 'OUT_OF_SERVICE',
  changedOn: '2026-11-27', changedAt: '2026-11-26T21:00:00Z' };

test('asset drafts canonicalize references and never copy protected read data into write receipts', () => {
  assert.deepEqual(assetDraft.parse({ kind: 'asset-new', category, tag: ' tag.1 ', label: ' One synthetic asset ' }),
    { kind: 'asset-new', category, tag: 'TAG.1', label: 'One synthetic asset' });
  assert.equal(assetDraft.safeParse({ kind: 'category-new', code: 'bad.code', label: 'Synthetic' }).success, false);
  assert.equal(assetDraft.safeParse({ kind: 'asset-state', category, asset, expectedRevision: 2, state: 'AVAILABLE', amount: 1 }).success, false);
  assert.deepEqual(assetWriteReceipt.parse({ id: asset, revision: 3, tag: 'PRIVATE', owner: 'ignored' }), { id: asset, revision: 3 });
  assert.deepEqual(assetEventReceipt.parse({ ...event, state: 'PRIVATE' }), { id: operationId, assetRevision: 3 });
  assert.deepEqual(['0', '01', '1e3', '9007199254740991', '42'].map(assetRevisionInput), [0, undefined, undefined, undefined, 42]);
});
test('state events require legal chains and immutable revision cursors even with gaps', () => {
  assert.deepEqual(nextAssetStates('AVAILABLE'), ['OUT_OF_SERVICE']);
  assert.deepEqual(nextAssetStates('OUT_OF_SERVICE'), ['AVAILABLE', 'RETIRED']);
  assert.deepEqual(nextAssetStates('RETIRED'), []);
  assert.equal(assetEvent.safeParse({ ...event, afterState: 'RETIRED' }).success, false);
  const first = assetEvent.parse(event);
  const last = assetEvent.parse({ ...event, id: asset, assetRevision: 5, beforeState: 'OUT_OF_SERVICE', afterState: 'RETIRED' });
  assert.equal(orderedAssetEvents([first, last], 2), true);
  assert.equal(orderedAssetEvents([first, { ...first, id: asset, assetRevision: 5 }], 2), false);
  assert.equal(orderedAssetEvents([first], 3), false);
});
test('exact asset review is encrypted, deduplicable and bound to one school and session', async () => {
  const key = new Uint8Array(32).fill(64);
  const review = { kind: 'review', change: { kind: 'asset-state', category, asset, operationId, expectedRevision: 3, state: 'RETIRED' } } as const;
  const sealed = await sealAssetRegister(key, 'first session', school, review);
  assert.ok(!sealed.includes(asset) && !sealed.includes(operationId));
  assert.deepEqual(await openAssetRegister(key, sealed, 'first session', school), review);
  assert.equal(await openAssetRegister(key, sealed, 'other session', school), null);
  assert.equal(await openAssetRegister(key, sealed, 'first session', otherSchool), null);
  assert.equal(assetQuery.safeParse({ category, asset }).success, false);
});
