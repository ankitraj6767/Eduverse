import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ownHomeworkAnswerInput, ownHomeworkAnswerSchema, ownHomeworkQuery, ownHomeworkSchema, ownStudentSchema } from '../lib/student-homework-contracts.ts';

const work = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
test('student homework and answer payloads expose only listed private fields', () => {
  assert.deepEqual(ownStudentSchema.parse({ displayName: 'Learner', subject: 'not-needed', studentId: work }), { displayName: 'Learner' });
  const assignment = { id: work, title: 'Written assignment', instructions: '<b>Read as plain text</b>', dueOn: '2028-02-29',
    classLabel: 'Science', section: 'A', subjectLabel: 'Chemistry', submissionRevision: null };
  assert.deepEqual(ownHomeworkSchema.parse({ ...assignment, studentId: work, published: true }), assignment);
  assert.equal(ownHomeworkSchema.safeParse({ ...assignment, submissionRevision: 0 }).success, false);
  const answer = { answer: '<img src=x onerror=alert(1)>', revision: 1, submittedAt: '2026-11-26T10:00:00+05:30' };
  assert.deepEqual(ownHomeworkAnswerSchema.parse({ ...answer, studentId: work }), answer);
});

test('written answers validate plain text and exact bounded revision, including initial zero', () => {
  assert.deepEqual(ownHomeworkAnswerInput.parse({ answer: '  Line 1\nLine 2  ', expectedRevision: '0' }), { answer: 'Line 1\nLine 2', expectedRevision: 0 });
  assert.equal(ownHomeworkAnswerInput.safeParse({ answer: ' ', expectedRevision: '0' }).success, false);
  assert.equal(ownHomeworkAnswerInput.safeParse({ answer: 'a'.repeat(4001), expectedRevision: '0' }).success, false);
  for (const expectedRevision of ['00', '1.1', ' 1', '9007199254740991', '1e3', '-1', 1]) {
    assert.equal(ownHomeworkAnswerInput.safeParse({ answer: 'valid answer', expectedRevision }).success, false);
  }
  assert.equal(ownHomeworkQuery.safeParse({ work: ['x', work] }).success, false);
  assert.equal(ownHomeworkQuery.safeParse({ work, after: '../admin' }).success, false);
});
