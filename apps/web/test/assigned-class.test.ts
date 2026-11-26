import { test } from 'node:test';
import assert from 'node:assert/strict';
import { assignedClassSchema } from '../lib/assigned-class-contracts.ts';

test('class assignment carries exact school-scoped class metadata and explicit attendance flags', () => {
  const record = {
    yearId: '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f', yearLabel: 'Fixture Year',
    startsOn: '2025-06-01', endsOn: '2026-12-31', classId: 'cc7179b4-2e10-4c28-ac76-543144c29a27',
    label: 'Fixture class', section: 'A', attendanceAvailable: true, canMarkAttendance: false,
  };
  assert.deepEqual(assignedClassSchema.parse({ ...record, schoolPermissions: ['students.read'] }), record);
  assert.equal(assignedClassSchema.safeParse({ ...record, endsOn: '2025-05-31' }).success, false);
  assert.equal(assignedClassSchema.safeParse({ ...record, canMarkAttendance: undefined }).success, false);
});
