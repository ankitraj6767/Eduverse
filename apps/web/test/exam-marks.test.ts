import assert from 'node:assert/strict';
import test from 'node:test';
import { policySchema, markInputSchema, markPolicyInput, markQuery, markRosterRowSchema, markTransitionInput, staffMarkSchema } from '../lib/exam-mark-contracts.ts';

test('mark input parses exact scale without scientific notation and distinguishes scores from absences', () => {
  assert.equal(markPolicyInput.parse({ maximumPoints: '999999.99' }).maximumPoints, 999999.99);
  for (const maximumPoints of ['0', '1e2', '00.1', '.5', '0.001', '1000000'])
    assert.equal(markPolicyInput.safeParse({ maximumPoints }).success, false);
  assert.deepEqual(markInputSchema.parse({ status: 'SCORED', points: '0.00', expectedRevision: '0' }), { status: 'SCORED', points: 0, expectedRevision: 0 });
  assert.deepEqual(markInputSchema.parse({ status: 'ABSENT', points: null, expectedRevision: '1' }), { status: 'ABSENT', points: null, expectedRevision: 1 });
  assert.equal(markInputSchema.safeParse({ status: 'EXEMPT', points: '1', expectedRevision: '1' }).success, false);
});
test('mark views preserve separate released and current versions, approval and exact optimistic versions', () => {
  const row = { status: 'SCORED', points: 8.25, maximumPoints: 10, revision: 5, version: 2, approvedVersion: null, releasedVersion: 1 };
  assert.deepEqual(staffMarkSchema.parse(row), row);
  assert.equal(staffMarkSchema.safeParse({ ...row, points: 10.001 }).success, false);
  assert.equal(staffMarkSchema.safeParse({ ...row, approvedVersion: 1 }).success, false);
  assert.equal(markTransitionInput.parse({ action: 'WITHDRAW', expectedRevision: '5', version: '1' }).version, 1);
  assert.equal(markTransitionInput.safeParse({ action: 'RELEASE', expectedRevision: '9007199254740991', version: '5' }).success, false);
});
test('roster strips private extras and refuses an independent student URL', () => {
  const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  const row = { studentId: uid, studentName: 'Synthetic Learner' };
  assert.deepEqual(markRosterRowSchema.parse({ ...row, studentNumber: 'Not needed', birthDate: '2000-01-01' }), row);
  assert.equal(markQuery.safeParse({ student: uid }).success, false);
});

test('policy setup accepts only an explicit immutable scale ID and keeps scale and roster routes separate', () => {
  const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  assert.equal(markPolicyInput.parse({ maximumPoints: '100' }).gradingScaleId, null);
  assert.equal(markPolicyInput.parse({ maximumPoints: '100', gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markPolicyInput.safeParse({ maximumPoints: '100', gradingScaleId: 'latest' }).success, false);
  assert.equal(policySchema.parse({ maximumPoints: 100, gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markQuery.safeParse({ exam: id, scale: id, student: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scale: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scaleAfter: id }).success, true);
});
