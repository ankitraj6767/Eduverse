import assert from 'node:assert/strict';
import { test } from 'node:test';
import { exactRecordedMinor, operationForRecording, recordedFeeLedgerSchema, recordPaymentFields, reversalFields } from '../lib/recorded-fee-payment-contracts.ts';

test('offline receipts convert currency precisely without floating round-off', () => {
  assert.equal(exactRecordedMinor('0.009', 3), 9);
  assert.equal(exactRecordedMinor('12', 0), 12);
  assert.equal(exactRecordedMinor('90071992547409.91', 2), Number.MAX_SAFE_INTEGER);
  for (const raw of ['90071992547409.92', '1.001', '1,00', '+1', '1e2', '0', '-2'])
    assert.equal(exactRecordedMinor(raw, 2), undefined);
  assert.equal(exactRecordedMinor('1.0', 0), undefined);
});
test('confirmation, date and reversal reason are separately validated', () => {
  const input = {method: 'CASH', amount: '2.50', receivedOn: '2026-02-29', confirmed: 'yes'};
  assert.equal(recordPaymentFields.safeParse(input).success, false);
  assert.equal(recordPaymentFields.safeParse({...input, receivedOn: '2028-02-29', confirmed: 'not yet'}).success, false);
  assert.equal(recordPaymentFields.safeParse({...input, receivedOn: '2028-02-29'}).success, true);
  assert.equal(reversalFields.safeParse({reason: 'Wrong\nentry', confirmed: 'yes'}).success, false);
  assert.equal(reversalFields.safeParse({reason: 'Duplicate entry', confirmed: 'yes'}).success, true);
});
test('retry in the same invoice scope retains one strong operation identifier', () => {
  const contents = new Map<string, string>();
  const storage = {getItem: (k: string) => contents.get(k) ?? null, setItem: (k: string, v: string) => contents.set(k, v)};
  const a = '6f1ae115-9e16-4ef5-a47a-aceea3dd5735';
  const b = '0061ee87-8d80-4e7f-9d6b-56fd3789963a';
  assert.equal(operationForRecording(storage, 'invoice-one', () => a), a);
  assert.equal(operationForRecording(storage, 'invoice-one', () => b), a);
  assert.equal(operationForRecording(storage, 'invoice-two', () => b), b);
  contents.set('invoice-three', 'corrupt');
  assert.throws(() => operationForRecording(storage, 'invoice-three', () => a));
  assert.throws(() => operationForRecording({...storage, setItem: () => {}}, 'invoice-four', () => a));
});
test('balance must reconcile exactly and parsing strips non-ledger fields', () => {
  const balance = {currency: 'KWD', currencyMinorDigits: 3, invoiceMinor: 1234, recordedMinor: 1, remainingMinor: 1233};
  assert.equal(recordedFeeLedgerSchema.safeParse({balance: {...balance, remainingMinor: 1234}, payments: []}).success, false);
  const result = recordedFeeLedgerSchema.parse({balance: {...balance, transferAccount: 'never show'}, payments: [], staffActor: 'omit'});
  assert.deepEqual(result, {balance, payments: []});
});
