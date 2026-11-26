import { test } from 'node:test';
import assert from 'node:assert/strict';
import { groupExamsOnPage, personalExam, personalExamQuery } from '../lib/personal-exam-contracts.ts';

const sample = { id: '34f5f2c8-2150-4499-ac5d-13715ae96e2f', title: 'Written exam', examOn: '2028-02-29',
  startsAt: '09:30', endsAt: '10:40', classLabel: 'Grade 8', section: 'A', subjectLabel: 'Science', room: null };

test('linked exam contract retains scheduling fields only, without identity or marks', () => {
  assert.deepEqual(personalExam.parse({ ...sample, studentId: sample.id, marks: 84, grade: 'A', state: 'PUBLISHED', revision: 3 }), sample);
  assert.equal(personalExam.parse({ ...sample, room: undefined }).room, null);
  for (const input of [{ examOn: '2029-02-29' }, { startsAt: '9:30' }, { startsAt: '10:40' }, { endsAt: '24:00' }]) {
    assert.equal(personalExam.safeParse({ ...sample, ...input }).success, false);
  }
  assert.equal(personalExamQuery.safeParse({ after: [sample.id, sample.id] }).success, false);
  assert.equal(personalExamQuery.safeParse({ after: '../students' }).success, false);
});

test('a calendar page groups by the school date and sorts sessions without altering cursor order', () => {
  const early = { ...sample, title: 'Earlier exam', startsAt: '08:00' };
  const later = { ...sample, title: 'Different date exam', examOn: '2028-03-01' };
  const page = [later, sample, early];
  assert.deepEqual(groupExamsOnPage(page), [['2028-02-29', [early, sample]], ['2028-03-01', [later]]]);
  assert.deepEqual(page, [later, sample, early]);
});
