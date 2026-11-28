import assert from 'node:assert/strict';
import test from 'node:test';
import { FAMILY_RECEIPT_PAGE, familyReceiptCursor, familyReceiptLedger, receiptsInScope } from '../lib/family-receipt-contracts.ts';
import { showMinorAmount } from '../lib/fee-plan-contracts.ts';

const row = (n: number) => ({
  id: '98193d07-c52f-4a68-bf32-' + String(n).padStart(12, '0'),
  receiptReference: 'RCPT-98193D07C52F4A68BF32' + String(n).padStart(12, '0'),
  method: 'CHEQUE', receivedOn: '2026-02-28', amountMinor: 112,
  reversed: n === 2, createdAt: '2026-02-28T12:30:00Z', accountNumber: 'do not expose',
});
const balance = { currency: 'KWD', currencyMinorDigits: 3, invoiceMinor: 1234, recordedMinor: 112, remainingMinor: 1122 };
const invoice = { currency: 'KWD', currencyMinorDigits: 3, totalMinor: 1234 };
test('receipt projections retain exact amount, school date and reversal but discard extra staff/banking details', () => {
  const actual = familyReceiptLedger.parse({ balance, payments: [row(1), row(2)], hidden: 10 });
  assert.equal(showMinorAmount(actual.balance.remainingMinor, actual.balance.currencyMinorDigits, actual.balance.currency), 'KWD 1.122');
  assert.equal(actual.payments[1].reversed, true);
  assert.equal(actual.payments[1].receivedOn, '2026-02-28');
  assert.ok(!Object.hasOwn(actual, 'hidden') && !Object.hasOwn(actual.payments[0], 'accountNumber') && !Object.hasOwn(actual.payments[0], 'createdAt'));
  assert.ok(receiptsInScope(actual, invoice));
});
test('phoney cursors, incoherent amounts, duplicate or out-of-order pages and foreign invoice totals are rejected', () => {
  assert.equal(familyReceiptCursor.safeParse(row(1).id.toUpperCase()).success, false);
  assert.equal(familyReceiptCursor.safeParse([row(1).id]).success, false);
  assert.equal(familyReceiptLedger.safeParse({ balance: { ...balance, remainingMinor: 1 }, payments: [] }).success, false);
  assert.equal(familyReceiptLedger.safeParse({ balance, payments: [{ ...row(1), amountMinor: Number.MAX_SAFE_INTEGER + 1 }] }).success, false);
  assert.equal(familyReceiptLedger.safeParse({ balance, payments: [{ ...row(1), receivedOn: '2026-02-30' }] }).success, false);
  assert.equal(familyReceiptLedger.safeParse({ balance, payments: Array.from({ length: FAMILY_RECEIPT_PAGE + 2 }, (_, n) => row(n + 1)) }).success, false);
  for (const payments of [[row(2), row(1)], [row(2), row(2)], [{ ...row(2), amountMinor: 1235 }]]) {
    assert.equal(receiptsInScope(familyReceiptLedger.parse({ balance, payments }), invoice), false);
  }
  const actual = familyReceiptLedger.parse({ balance, payments: [row(2)] });
  assert.equal(receiptsInScope(actual, invoice, row(1).id), true);
  assert.equal(receiptsInScope(actual, invoice, row(2).id), false);
  assert.equal(receiptsInScope(actual, { ...invoice, totalMinor: 99 }), false);
});

test('a complete first page reconciles all active receipts exactly, excluding reversals', () => {
  const ledger = (recordedMinor: number, payments: ReturnType<typeof row>[]) =>
    familyReceiptLedger.parse({balance:{...balance,recordedMinor,remainingMinor:balance.invoiceMinor-recordedMinor},payments});
  const payments = [row(1),row(2),row(3)];
  assert.equal(receiptsInScope(ledger(224,payments),invoice),true);
  assert.equal(receiptsInScope(ledger(223,payments),invoice),false);
  assert.equal(receiptsInScope(ledger(225,payments),invoice),false);
  assert.equal(receiptsInScope(ledger(0,[row(2)]),invoice),true);
  assert.equal(receiptsInScope(ledger(0,[]),invoice),true);
  assert.equal(receiptsInScope(ledger(1,[]),invoice),false);
});

test('lookahead or cursor permits a higher ledger total, but never less than included active receipts', () => {
  const payments = Array.from({length:FAMILY_RECEIPT_PAGE+1},(_,i)=>({...row(i+1),amountMinor:1}));
  const ledger = (recordedMinor: number, rows: typeof payments) =>
    familyReceiptLedger.parse({balance:{...balance,recordedMinor,remainingMinor:balance.invoiceMinor-recordedMinor},payments:rows});
  assert.equal(receiptsInScope(ledger(60,payments),invoice),true);
  assert.equal(receiptsInScope(ledger(23,payments),invoice),false); // the 25th row is real and non-reversed
  assert.equal(receiptsInScope(ledger(60,payments.slice(0,FAMILY_RECEIPT_PAGE)),invoice),false); // exactly 24 unpaged is complete
  assert.equal(receiptsInScope(ledger(60,[payments[2]]),invoice,row(2).id),true);
  assert.equal(receiptsInScope(ledger(0,[payments[2]]),invoice,row(2).id),false);
  assert.equal(receiptsInScope(ledger(60,[]),invoice,row(2).id),true);
});
