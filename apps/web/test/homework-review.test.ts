import assert from 'node:assert/strict';
import test from 'node:test';
import { gradeInputSchema, homeworkFeedbackSchema, releaseInputSchema, reviewedSubmissionSchema } from '../lib/homework-review-contracts.ts';

const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const form = { submissionRevision: '1', expectedRevision: '0', score: '0', maxScore: '1000', comment: '  Nice work.  ' };
test('feedback validates both exact revisions and whole-number scores against the maximum', () => {
  assert.deepEqual(gradeInputSchema.parse(form), { ...form, submissionRevision: 1, expectedRevision: 0, score: 0, maxScore: 1000, comment: 'Nice work.' });
  for (const bad of [{ submissionRevision: '0' }, { expectedRevision: '9007199254740991' }, { score: '0.5' },
    { score: '1e2' }, { maxScore: '0' }, { maxScore: '1001' }, { score: '2', maxScore: '1' }, { comment: 'x'.repeat(2001) }])
    assert.equal(gradeInputSchema.safeParse({ ...form, ...bad }).success, false);
  assert.equal(releaseInputSchema.safeParse({ published: 'true', expectedRevision: '0' }).success, false);
  assert.equal(releaseInputSchema.parse({ published: 'false', expectedRevision: '1' }).published, false);
});
test('staff submission and feedback views carry only explicit fields and preserve plain text', () => {
  const date = '2026-11-27T13:15:00Z';
  const answer = '<img onerror=bad>\nsecond line';
  const row = reviewedSubmissionSchema.parse({ studentId: id, studentName: 'Synthetic Learner', revision: 1, answer, submittedAt: date, email: 'private@example.test' });
  assert.equal(row.answer, answer);
  assert.equal('email' in row, false);
  const feedback = { submissionRevision: 1, score: 2, maxScore: 3, comment: answer, published: false, revision: 1, gradedAt: date };
  assert.deepEqual(homeworkFeedbackSchema.parse({ ...feedback, actor: 'private' }), feedback);
  assert.equal(homeworkFeedbackSchema.safeParse({ ...feedback, score: 4 }).success, false);
});
