import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { completeFamilyReceiptPoint, familyReceiptPoint, selectFamilyReceiptPoint } from '../lib/family-receipt-point.ts';

const receiptReference = 'RCPT-93BE99A529784C3A9D5A000000000025';
const point = familyReceiptPoint(receiptReference)!;
test('full printed receipt reference yields one unsigned UUID precedent without scanning any page', () => {
  assert.equal(point.id, '93be99a5-2978-4c3a-9d5a-000000000025');
  assert.equal(point.query, 'limit=1&after=93be99a5-2978-4c3a-9d5a-000000000024');
  assert.equal(familyReceiptPoint('RCPT-80000000000000000000000000000000')?.after,
    '7fffffff-ffff-ffff-ffff-ffffffffffff');
  for (const wrong of [receiptReference.toLowerCase(), 'RCPT-'+'0'.repeat(32), receiptReference.slice(1), receiptReference + '\n',
    receiptReference.replace('93','9G'), receiptReference + 'Z', '']) assert.equal(familyReceiptPoint(wrong), null);
});

test('a stale or neighboring receipt cannot provide recorded or reversed status', () => {
  const recorded = { id: point.id, reversed: false };
  const reversed = { ...recorded, reversed: true };
  const neighbor = { id: point.after, reversed: false };
  assert.equal(selectFamilyReceiptPoint(point, [recorded]), recorded);
  assert.equal(selectFamilyReceiptPoint(point, [reversed]), reversed);
  assert.equal(selectFamilyReceiptPoint(point, [neighbor]), null);
  assert.equal(selectFamilyReceiptPoint(point, [recorded, reversed]), null);
  assert.equal(selectFamilyReceiptPoint(point, []), null);
});

test('only complete JSON status can carry the exact issued receipt', () => {
  const headers = new Headers({ 'content-type': 'application/json;charset=UTF-8' });
  assert.equal(completeFamilyReceiptPoint({ status: 200, headers }), true);
  assert.equal(completeFamilyReceiptPoint({ status: 206, headers }), false);
  headers.set('Content-Range', 'bytes 0-500/501');
  assert.equal(completeFamilyReceiptPoint({ status: 200, headers }), false);
  headers.delete('Content-Range'); headers.set('content-type','application/pdf');
  assert.equal(completeFamilyReceiptPoint({ status: 200, headers }), false);
});
