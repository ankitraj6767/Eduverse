import { test } from 'node:test';
import assert from 'node:assert/strict';
import { reportCardCohortSchema, reportCardDiscoveryQuery, reportCardDiscoveryUrl, reportCardRosterRowSchema } from '../lib/report-card-discovery-contracts.ts';

const yearId = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const termId = '1d7defc2-9b5b-4008-8c1f-d41deea0db93';
const classId = '79e0852f-f4c1-433f-a222-8bf7426be438';
const cursor = termId + '~' + classId;

test('scoped report-class choices use canonical paired cursors and reject coordinate tampering', () => {
  const value = { cursor, yearId, yearLabel: '2026', termId, termLabel: 'Term One', classId, classLabel: 'Grade 7', section: 'A' };
  assert.deepEqual(reportCardCohortSchema.parse({ ...value, roster: ['private data'] }), value);
  assert.equal(reportCardCohortSchema.safeParse({ ...value, classId: yearId }).success, false);
  for (const cohort of [cursor.toUpperCase(), termId + '/' + classId, termId + '~../private', [cursor]])
    assert.equal(reportCardDiscoveryQuery.safeParse({ cohort }).success, false);
  assert.equal(reportCardDiscoveryQuery.safeParse({ after: yearId }).success, false);
  assert.equal(new URL(reportCardDiscoveryUrl(yearId, { cohort: cursor }), 'https://eduverse.example.test').searchParams.get('cohort'), cursor);
});
test('report roster adapters never expose contact information or student numbers', () => {
  assert.deepEqual(reportCardRosterRowSchema.parse({ studentId: yearId, studentName: 'Fixture Student', number: 'ignore', email: 'ignore' }),
    { studentId: yearId, studentName: 'Fixture Student' });
});
