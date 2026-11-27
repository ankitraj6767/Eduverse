import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  canWithdrawMyStaffLeave, matchesMyStaffLeaveReview, myStaffLeaveQuery, myStaffLeaveRecord, myStaffLeaveSelection,
  orderedStaffLeavePage, staffLeaveDayCount, staffLeaveMaximumEnd,
} from '../lib/my-staff-leave-contracts.ts';
import { openMyStaffLeave, sealMyStaffLeave } from '../lib/my-staff-leave-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other = '18fb5383-c059-4782-b33f-052a73d8f850';
const category = '81a1db98-7a83-41d4-937f-000000000001';
const leave = '273ac756-11c5-4e45-b553-000000000001';
const operation = '42c465ca-94cf-444a-9a81-000000000001';
const row = { id: leave, categoryId: category, categoryLabel: 'School category', startsOn: '2027-01-01', endsOn: '2027-01-30',
  state: 'PENDING', revision: 0 };

test('school leave counts literal calendar days, including leap-day and DST boundaries', () => {
  assert.equal(staffLeaveDayCount('2028-02-28', '2028-03-01'), 3);
  assert.equal(staffLeaveDayCount('2027-03-13', '2027-03-15'), 3);
  assert.equal(staffLeaveDayCount(row.startsOn, row.endsOn), 30);
  assert.equal(staffLeaveMaximumEnd('2027-01-01'), '2027-01-30');
  assert.equal(staffLeaveMaximumEnd('9999-12-31'), '9999-12-31');
  assert.equal(staffLeaveMaximumEnd('2027-02-29'), undefined);
  for (const endsOn of ['2026-12-31', '2027-01-31', '2027-02-29', '2027-01-30T00:00Z']) {
    assert.equal(myStaffLeaveRecord.safeParse({ ...row, endsOn }).success, false);
  }
  assert.equal(myStaffLeaveRecord.safeParse({ ...row, endsOn: row.startsOn }).success, true);
});

test('my leave projection strips staff identity and only accepts an exact pending withdrawal outcome', () => {
  const exact = myStaffLeaveRecord.parse({ ...row, staffLabel: 'Someone', medicalReason: 'example' });
  assert.deepEqual(exact, row);
  assert.equal(canWithdrawMyStaffLeave(exact), true);
  assert.equal(canWithdrawMyStaffLeave({ ...exact, state: 'APPROVED' }), false);
  assert.equal(canWithdrawMyStaffLeave({ ...exact, revision: Number.MAX_SAFE_INTEGER }), false);
  const withdraw = { kind: 'withdraw-review', leave, revision: 0 } as const;
  assert.equal(matchesMyStaffLeaveReview({ ...exact, state: 'WITHDRAWN', revision: 1 }, withdraw), true);
  assert.equal(matchesMyStaffLeaveReview({ ...exact, state: 'WITHDRAWN', revision: 2 }, withdraw), false);
  assert.equal(matchesMyStaffLeaveReview({ ...exact, state: 'APPROVED', revision: 1 }, withdraw), false);
  assert.equal(orderedStaffLeavePage([{ id: leave }], leave), false);
  assert.equal(orderedStaffLeavePage([{ id: leave }], other), true);
});

test('retryable leave review seals the exact operation and dates and denies cross-session/tenant reuse', async () => {
  const key = new Uint8Array(32).fill(23);
  const review = myStaffLeaveSelection.parse({ kind: 'submit-review', category, operation, startsOn: row.startsOn, endsOn: row.endsOn });
  const sealed = await sealMyStaffLeave(key, 'session-one', school, review);
  assert.ok(!sealed.includes(operation) && !sealed.includes(row.startsOn));
  assert.deepEqual(await openMyStaffLeave(key, sealed, 'session-one', school), review);
  assert.equal(await openMyStaffLeave(key, sealed, 'session-two', school), null);
  assert.equal(await openMyStaffLeave(key, sealed, 'session-one', other), null);
  assert.equal(myStaffLeaveQuery.safeParse({ leave }).success, false);
});
