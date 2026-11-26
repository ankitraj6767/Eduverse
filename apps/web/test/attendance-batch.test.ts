import assert from 'node:assert/strict';
import test from 'node:test';
import { attendanceBatchInput, exactBatchResult, prepareBatch } from '../lib/attendance-batch-contracts.ts';

const learner = (n: number) => '96d5bcb8-0ed4-4140-b13d-' + String(n).padStart(12, '0');
const mark = (n: number) => ({ studentId: learner(n), status: 'PRESENT' as const, expectedRevision: 0 });
test('batch bodies require 1–50 unique students, explicit statuses and exact safe integer revisions', () => {
  assert.equal(attendanceBatchInput.safeParse({ marks: [] }).success, false);
  assert.equal(attendanceBatchInput.safeParse({ marks: Array.from({ length: 50 }, (_, n) => mark(n)) }).success, true);
  assert.equal(attendanceBatchInput.safeParse({ marks: Array.from({ length: 51 }, (_, n) => mark(n)) }).success, false);
  assert.equal(attendanceBatchInput.safeParse({ marks: [mark(1), mark(1)] }).success, false);
  for (const bad of [{ status: '' }, { expectedRevision: -1 }, { expectedRevision: '1' }, { expectedRevision: Number.MAX_SAFE_INTEGER }]) {
    assert.equal(attendanceBatchInput.safeParse({ marks: [{ ...mark(1), ...bad }] }).success, false);
  }
});
test('draft maps only explicitly chosen eligible rows, and acknowledgment must match every mark exactly', () => {
  const rows = [
    { studentId: learner(1), studentNumber: 'FIRST', displayName: 'One', status: null, revision: null },
    { studentId: learner(2), studentNumber: 'SECOND', displayName: 'Two', status: 'EXCUSED' as const, revision: 2 },
    { studentId: learner(3), studentNumber: 'THIRD', displayName: 'Three', status: null, revision: null },
  ];
  const draft = { [learner(1)]: 'PRESENT' as const, [learner(2)]: 'EXCUSED' as const, [learner(4)]: 'LATE' as const };
  const open = { closed: false, requiresApprovalForExisting: false };
  assert.deepEqual(prepareBatch(rows, draft, open), [mark(1)]);
  assert.deepEqual(prepareBatch(rows, { ...draft, [learner(2)]: 'LATE' }, { ...open, requiresApprovalForExisting: true }), [mark(1)]);
  assert.deepEqual(prepareBatch(rows, draft, { ...open, closed: true }), []);
  assert.ok(exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(1), status: 'PRESENT', revision: 1 }] }));
  assert.ok(!exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(2), status: 'PRESENT', revision: 1 }] }));
  assert.ok(!exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(1), status: 'PRESENT', revision: 2 }] }));
});
