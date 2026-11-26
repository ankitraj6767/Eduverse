import assert from 'node:assert/strict';
import test from 'node:test';
import { changeExamSchema, newExamSchema, personalExamSchema } from '../lib/exam-contracts.ts';

const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const base = { yearId: uid, termId: uid, classId: uid, subjectId: uid, title: '  Practice exam  ', examOn: '2028-02-29',
  startsAt: '09:30', endsAt: '10:15', room: ' ' };
test('exam scheduling uses exact same-day local dates and clocks', () => {
  assert.equal(newExamSchema.parse(base).title, 'Practice exam');
  assert.equal(newExamSchema.parse(base).room, null);
  for (const fields of [{ examOn: '2025-02-29' }, { endsAt: '09:30' }, { endsAt: '09:29' },
    { startsAt: '9:30' }, { endsAt: '24:00' }, { endsAt: '10:15:00' }, { title: '' }])
    assert.equal(newExamSchema.safeParse({ ...base, ...fields }).success, false);
});
test('linked exam projection carries no student or internal IDs; cancellation revisions are bounded', () => {
  const parsed = personalExamSchema.parse({ ...base, room: null, id: uid, classLabel: 'Grade One', section: 'A', subjectLabel: 'Math', studentId: uid, state: 'PUBLISHED' });
  assert.equal('studentId' in parsed, false);
  assert.equal('state' in parsed, false);
  assert.equal('classId' in parsed, false);
  assert.deepEqual(changeExamSchema.parse({ state: 'CANCELLED', expectedRevision: '0' }), { state: 'CANCELLED', expectedRevision: 0 });
  for (const expectedRevision of ['9007199254740991', '01', '-1', '1.0', '1e2'])
    assert.equal(changeExamSchema.safeParse({ state: 'PUBLISHED', expectedRevision }).success, false);
});
