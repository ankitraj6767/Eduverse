import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  exactInteger, orderedStockLedger, stockConfirmation, stockDraft, stockItemReceipt, stockMovement, stockMovementReceipt, stockRegisterQuery,
} from '../lib/stock-register-contracts.ts';
import { sealStockRegister, openStockRegister } from '../lib/stock-register-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other = '18fb5383-c059-4782-b33f-052a73d8f850';
const item = '61e43257-240e-4d4a-ada3-000000000001';
const operationId = '61e43257-240e-4d4a-ada3-000000000002';
const movement = { id: operationId, itemRevision: 3, direction: 'USED', amount: 3,
  previousQuantity: 9, resultingQuantity: 6, movedOn: '2026-11-27', movedAt: '2026-11-26T20:20:00Z' };

test('stock parsing accepts only safe integer units and copies no protected fields into receipts', () => {
  for (const wrong of ['', '01', '1e3', '-1', '1.5', '1000001', '9007199254740993', ' 3']) {
    assert.equal(exactInteger(wrong, 1, 1_000_000), undefined);
  }
  assert.equal(exactInteger('1000000', 1, 1_000_000), 1000000);
  assert.deepEqual(stockDraft.parse({ kind: 'create', code: ' kit-1 ', label: 'Kit', unitLabel: 'each' }),
    { kind: 'create', code: 'KIT-1', label: 'Kit', unitLabel: 'each' });
  assert.equal(stockDraft.safeParse({ kind: 'retire', item, expectedRevision: Number.MAX_SAFE_INTEGER }).success, false);
  assert.deepEqual(stockItemReceipt.parse({ id: item, active: false, revision: 5, label: 'Private', quantity: 3 }),
    { id: item, active: false, revision: 5 });
  assert.deepEqual(stockMovementReceipt.parse({ ...movement, author: 'ignored' }), { id: operationId, itemRevision: 3 });
});
test('stock ledger allows revision gaps but rejects incorrect arithmetic and repeated or reversed pages', () => {
  const row = stockMovement.parse({ ...movement, actorSubject: 'ignored' });
  assert.deepEqual(row, movement);
  assert.equal(stockMovement.safeParse({ ...movement, resultingQuantity: 8 }).success, false);
  assert.equal(stockMovement.safeParse({ ...movement, movedOn: '2026-02-29' }).success, false);
  assert.equal(orderedStockLedger([row, { ...row, id: item, itemRevision: 6 }], 1), true);
  assert.equal(orderedStockLedger([row, { ...row, itemRevision: 6 }], 1), false);
  assert.equal(orderedStockLedger([row], 3), false);
});
test('exact reviewed operation is encrypted and bound to workspace and session', async () => {
  const key = new Uint8Array(32).fill(61);
  const review = { kind: 'review', value: { kind: 'movement', item, expectedRevision: 2, direction: 'USED', amount: 3, operationId } } as const;
  const opaque = await sealStockRegister(key, 'first', school, review);
  assert.ok(!opaque.includes(item) && !opaque.includes(operationId));
  assert.deepEqual(await openStockRegister(key, opaque, 'first', school), review);
  assert.equal(await openStockRegister(key, opaque, 'second', school), null);
  assert.equal(await openStockRegister(key, opaque, 'first', other), null);
  assert.equal(stockRegisterQuery.safeParse({ item, after: 3 }).success, false);
});

test('an observation can use only the sealed original review with an explicit confirmation flag', async () => {
  const key = new Uint8Array(32).fill(19);
  const value = { kind: 'movement', item, expectedRevision: 2, direction: 'USED', amount: 3, operationId } as const;
  const selection = await sealStockRegister(key, 'first', school, { kind: 'review', value });
  assert.equal(stockConfirmation.safeParse({ school, selection, confirmed: true }).success, true);
  for (const raw of [
    { school, selection }, { school, selection, confirmed: false },
    { school, selection, confirmed: true, operationId }, { school, selection, confirmed: true, amount: 4 },
  ]) assert.equal(stockConfirmation.safeParse(raw).success, false);
  assert.deepEqual(await openStockRegister(key, selection, 'first', school), { kind: 'review', value });
  assert.equal(await openStockRegister(key, selection, 'other actor or rotated bearer', school), null);
  assert.equal(await openStockRegister(key, selection, 'first', other), null);
});

test('exact observation envelope keeps only the closed two-field receipt', () => {
  const exact = stockMovementReceipt.strict();
  assert.deepEqual(exact.parse({ id: operationId, itemRevision: 3 }), { id: operationId, itemRevision: 3 });
  for (const invalid of [
    { id: operationId, itemRevision: 3, resultingQuantity: 1 },
    { id: operationId, itemRevision: 3, actorSubject: 'private' },
    { id: operationId, itemRevision: 0 }, { id: operationId, itemRevision: 2.5 }, { id: 'unknown', itemRevision: 3 },
  ]) assert.equal(exact.safeParse(invalid).success, false);
});
