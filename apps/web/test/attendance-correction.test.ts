import assert from 'node:assert/strict';
import test from 'node:test';
import { correctionDecision, correctionQuery, correctionRequest, correctionView } from '../lib/attendance-correction-contracts.ts';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const view = { id, studentId: id, studentName: 'Synthetic Learner', originalStatus: 'ABSENT', requestedStatus: 'PRESENT',
  originalRevision: 1, state: 'PENDING', revision: 0, reason: '<em>Plain text only</em>', decisionReason: null, canDecide: false };
test('request needs an existing exact mark revision and bounded control-free reason', () => {
  const input = { studentId: id, expectedMarkRevision: '1', requestedStatus: 'PRESENT', reason: '  Corrected roster check.  ' };
  assert.equal(correctionRequest.parse(input).reason, 'Corrected roster check.');
  for (const reason of ['x'.repeat(401), ' ', 'Line\nbreak', 'Hidden\u200f']) assert.equal(correctionRequest.safeParse({ ...input, reason }).success, false);
  for (const expectedMarkRevision of ['0', '01', '9007199254740991', '1.2']) assert.equal(correctionRequest.safeParse({ ...input, expectedMarkRevision }).success, false);
  assert.equal(correctionQuery.safeParse({ year: id, class: id, date: '2026-02-29' }).success, false);
});
test('decisions only apply on pending revision, and views strip staff/learner extras', () => {
  assert.equal(correctionDecision.parse({ expectedRevision: '0', decision: 'REJECT', reason: 'Reviewed.' }).expectedRevision, 0);
  assert.equal(correctionDecision.safeParse({ expectedRevision: '1', decision: 'APPROVE', reason: 'Reviewed.' }).success, false);
  assert.deepEqual(correctionView.parse({ ...view, requesterName: 'unneeded', studentNumber: 'private' }), view);
  assert.equal(correctionView.safeParse({ ...view, state: 'APPROVED', revision: 1, canDecide: true, decisionReason: 'Reviewed' }).success, false);
  assert.equal(correctionView.safeParse({ ...view, requestedStatus: view.originalStatus }).success, false);
});
