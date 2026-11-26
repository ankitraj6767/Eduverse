import { test } from 'node:test';
import assert from 'node:assert/strict';
import { draftRevisionSchema, familyInvoiceSummarySchema, feeInvoiceSchema, issueRevisionSchema } from '../lib/fee-invoice-contracts.ts';

test('invoice summary minimizes family data, retains exact totals and validates lifecycle timestamps', () => {
  const id = '35f545da-a4d1-4238-89e9-52d772b95ec2';
  const clock = '2026-11-26T08:00:00Z';
  const staff = { id, planId: id, studentId: id, reference: 'Fixture reference', currency: 'KWD', currencyMinorDigits: 3,
    state: 'DRAFT', revision: 0, createdAt: clock, issuedAt: null };
  const lines = [{ label: 'Fixture fee', amountMinor: 1234, dueOn: '2025-07-01' }];
  assert.equal(feeInvoiceSchema.safeParse({ invoice: staff, lines, totalMinor: 1234 }).success, true);
  assert.equal(feeInvoiceSchema.safeParse({ invoice: staff, lines, totalMinor: 1235 }).success, false);
  assert.equal(feeInvoiceSchema.safeParse({ invoice: { ...staff, issuedAt: clock }, lines, totalMinor: 1234 }).success, false);
  const family = familyInvoiceSummarySchema.parse({ ...staff, studentName: 'Fixture student', issuedAt: clock, totalMinor: 1234 });
  assert.equal(Object.hasOwn(family, 'studentId'), false);
  assert.equal(Object.hasOwn(family, 'planId'), false);
  assert.equal(draftRevisionSchema.safeParse('9007199254740991').success, true);
  assert.equal(issueRevisionSchema.safeParse('9007199254740991').success, false);
});
