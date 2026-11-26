import assert from 'node:assert/strict';
import {test} from 'node:test';
import { exactReleasedStudentFeedback, studentFeedbackQuery, studentFeedbackRoute } from '../lib/student-feedback-contracts.ts';

const expected = { score: 0, maxScore: 12, comment: '<script>plain</script>' };
const input = { ...expected, gradedAt: '2026-11-26T09:20:00Z', published: true, submissionRevision: 2, revision: 3, staffSubject: 'never expose' };
test('student sees only exact presently released answer feedback and no internal fields', () => {
  assert.deepEqual(exactReleasedStudentFeedback(input, 2), expected);
  assert.equal(exactReleasedStudentFeedback(input, 1), null);
  assert.equal(exactReleasedStudentFeedback({...input, published: false}, 2), null);
  assert.throws(() => exactReleasedStudentFeedback({...input, score: 13}, 2));
});
test('feedback action pins the exact assignment fingerprint and positive safe submission revision', () => {
  const base = '/workspace/test/student';
  const assignment = 'a'.repeat(64);
  const link = new URL(studentFeedbackRoute(base, 'my-work', assignment, 2), 'https://local.example');
  assert.equal(link.pathname, base + '/my-work/feedback');
  assert.deepEqual(studentFeedbackQuery.parse(Object.fromEntries(link.searchParams)), {assignment, revision: 2});
  for (const revision of ['0', '01', '-1', '9007199254740992', ['2', '2']]) {
    assert.equal(studentFeedbackQuery.safeParse({assignment, revision}).success, false);
  }
  assert.equal(studentFeedbackQuery.safeParse({assignment, revision: '2', student: 'not accepted'}).success, false);
});
