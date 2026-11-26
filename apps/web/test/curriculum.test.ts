import { test } from 'node:test';
import assert from 'node:assert/strict';
import { newTermSchema, newSubjectSchema, newPeriodSchema } from '../lib/curriculum-contracts.ts';

test('curriculum validates date order and subject codes, and periods use same-day local minute precision', () => {
  assert.equal(newTermSchema.safeParse({ label: 'Fixture Term', startsOn: '2026-01-01', endsOn: '2025-12-31' }).success, false);
  assert.equal(newSubjectSchema.safeParse({ label: 'Fixture Subject', code: 'math_a' }).success, true);
  assert.equal(newSubjectSchema.safeParse({ label: 'Fixture Subject', code: '-math' }).success, false);
  const fields = {subjectId: '1ffda674-a297-42ef-b19d-3493b046eb82', weekday: '1', startsAt: '10:00', endsAt: '11:00', room: ' ', teacherSubject: ''};
  assert.deepEqual(newPeriodSchema.parse(fields), {...fields, weekday: 1, room: null, teacherSubject: null});
  for (const patch of [{weekday: '8'}, {endsAt: '09:00'}, {startsAt: '24:00'}, {endsAt: '11:00:01'}]) {
    assert.equal(newPeriodSchema.safeParse({...fields, ...patch}).success, false);
  }
});
