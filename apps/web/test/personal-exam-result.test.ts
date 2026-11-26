import { test } from 'node:test';
import assert from 'node:assert/strict';
import { personalExamResultUrl, pointsText, releasedExamResultSchema, resultQuerySchema } from '../lib/personal-exam-result-contracts.ts';

const scored = { version: 2, status: 'SCORED', points: 8.1, maximumPoints: 10 };
const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const child = '1d7defc2-9b5b-4008-8c1f-d41deea0db93';

test('released result validation preserves exact decimals and exposes no drafts or learner IDs', () => {
  assert.deepEqual(releasedExamResultSchema.parse({ ...scored, studentId: id, draft: true, revision: 3 }), scored);
  assert.equal(releasedExamResultSchema.parse({ ...scored, gradeLabel: ' A1 ' }).gradeLabel, 'A1');
  assert.equal(pointsText(8.1), '8.10');
  assert.equal(pointsText(0), '0.00');
  assert.equal(pointsText(999999.99), '999999.99');
  for (const data of [{ points: 8.101 }, { points: 11 }, { points: null }, { maximumPoints: 0 }, { status: 'UNKNOWN' }])
    assert.equal(releasedExamResultSchema.safeParse({ ...scored, ...data }).success, false);
  assert.equal(releasedExamResultSchema.safeParse({ ...scored, status: 'ABSENT' }).success, false);
  for (const status of ['ABSENT', 'EXEMPT'])
    assert.equal(releasedExamResultSchema.parse({ ...scored, status, points: null }).points, null);
});

test('result URLs use explicit scoped modes and validate both paging cursors', () => {
  assert.equal(resultQuerySchema.safeParse({ view: 'self', child }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'self', childAfter: child }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'family', child: [child] }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'family', childAfter: '../private' }).success, false);
  const query = resultQuerySchema.parse({ view: 'family', after: id, child });
  assert.equal(personalExamResultUrl(id, id, query), '/workspace/' + id + '/my-exams/' + id + '/result?view=family&after=' + id + '&child=' + child);
});
