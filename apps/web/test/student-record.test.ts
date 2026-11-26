import { test } from 'node:test';
import assert from 'node:assert/strict';
import { studentRecordSchema, studentRevisionSchema } from '../lib/student-record-contracts.ts';

test('student record stays minimal and name revision excludes changes to the student number', () => {
  const record = {
    id: 'f3b262be-254c-47b0-a8a1-955d63ad944c', studentNumber: 'PROFILE-1',
    displayName: ' Profile Learner ', revision: 0, address: 'Do not expose',
  };
  const parsed = studentRecordSchema.parse(record);
  assert.equal(parsed.displayName, 'Profile Learner');
  assert.equal(Object.hasOwn(parsed, 'address'), false);
  assert.deepEqual(studentRevisionSchema.parse({ displayName: ' New name ', expectedRevision: '0', studentNumber: 'change-me' }),
    { displayName: 'New name', expectedRevision: 0 });
  for (const expectedRevision of ['', '-1', '0.5', '9007199254740991']) {
    assert.equal(studentRevisionSchema.safeParse({ displayName: 'New name', expectedRevision }).success, false);
  }
  assert.equal(studentRevisionSchema.safeParse({ displayName: '  ', expectedRevision: '0' }).success, false);
});
