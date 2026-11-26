import assert from 'node:assert/strict';
import test from 'node:test';
import { attendanceSelection, familyAttendanceOwner, familyAttendanceRange, familyAttendanceRow, inAttendanceOrder } from '../lib/family-attendance-contracts.ts';

const day = '2025-09-21';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const mark = { cursor: day + '~' + id, date: day, status: 'PRESENT' as const, classLabel: 'Grade 1', section: 'B', yearLabel: '2025–26' };

test('attendance scopes verified owner modes and exact school-local date ranges', () => {
  assert.equal(familyAttendanceOwner.safeParse({ mode: 'student', child: id }).success, false);
  assert.equal(familyAttendanceOwner.safeParse({ mode: 'children', child: id }).success, true);
  assert.equal(attendanceSelection({}).kind, 'empty');
  for (const query of [{ from: day }, { from: day, to: '2025-09-20' }, { from: '2025-02-29', to: day },
    { from: '2024-08-01', to: day }, { from: [day, day], to: day }, { from: day, to: day, after: '2025-09-20~' + id },
    { from: day, to: day, after: day + '~' + id.toUpperCase() }]) assert.equal(attendanceSelection(query).kind, 'invalid');
  assert.equal(attendanceSelection({ from: day, to: day, after: mark.cursor }).kind, 'valid');
});

test('family rows exclude unmarked days and private extras and follow exact descending date plus year order', () => {
  assert.deepEqual(familyAttendanceRow.parse({ ...mark, studentId: id, reason: 'Not permitted' }), mark);
  assert.equal(familyAttendanceRow.safeParse({ ...mark, status: null }).success, false);
  assert.equal(familyAttendanceRow.safeParse({ ...mark, date: '2025-09-20' }).success, false);
  const range = familyAttendanceRange.parse({ from: day, to: day });
  const next = { ...mark, cursor: day + '~166ec2d9-d684-49d8-8c9b-ab8410aff408' };
  assert.equal(inAttendanceOrder([mark, next], range), true);
  assert.equal(inAttendanceOrder([next, mark], range), false);
  assert.equal(inAttendanceOrder([mark, mark], range), false);
  assert.equal(inAttendanceOrder([mark], { ...range, after: mark.cursor }), false);
});
