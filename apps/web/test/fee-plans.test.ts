import { test } from 'node:test';
import assert from 'node:assert/strict';
import { feeCurrencySchema, feePublicationInput, parseMinorAmount, showMinorAmount } from '../lib/fee-plan-contracts.ts';

test('fee amounts parse and display exactly in 0–3 decimal places without rounding or scientific notation', () => {
  assert.equal(parseMinorAmount(' 100 ', 0), 100);
  assert.equal(parseMinorAmount('0.10', 2), 10);
  assert.equal(parseMinorAmount('1234.567', 3), 1234567);
  assert.equal(parseMinorAmount('0001.2', 2), 120);
  assert.equal(parseMinorAmount('100000000.00', 2), 10_000_000_000);
  for (const [value, precision] of [['1.00', 0], ['0.001', 2], ['0', 2], ['100000000.01', 2],
    ['1,234.56', 2], ['1e3', 2], ['-1.2', 2], ['12.', 2], ['12', -1]] as const) {
    assert.equal(parseMinorAmount(value, precision), undefined);
  }
  assert.equal(showMinorAmount(1234567, 3, 'KWD'), 'KWD 1,234.567');
  assert.equal(showMinorAmount(1234, 0, 'JPY'), 'JPY 1,234');
  assert.equal(showMinorAmount(10, 2, 'INR'), 'INR 0.10');
  assert.equal(feeCurrencySchema.safeParse({code: 'XXX', currencyMinorDigits: -1}).success, false);
  assert.equal(feePublicationInput.safeParse({published: true, expectedRevision: '9007199254740991'}).success, false);
});
