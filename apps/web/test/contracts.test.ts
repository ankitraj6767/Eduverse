import { test } from 'node:test';
import assert from 'node:assert/strict';
import { schoolMemberSchema, schoolMemberSubject } from '../lib/member-contracts.ts';
import { attendanceDateSchema, attendanceInputSchema, attendanceRosterRowSchema, canAccessAttendance } from '../lib/attendance-contracts.ts';
import { newAcademicYearSchema, newAcademicClassSchema, roleAssignmentSchema, canEditRole, createRoleSchema, reviseRoleSchema, brandConfigurationSchema, brandSchema, readableAccent, reviseBrandSchema, slugSchema } from '../lib/contracts.ts';
import { seal, sessionKey, sessionSchema, unseal } from '../lib/session-crypto.ts';

test('public tenant slug and brand exclude injection, PII, and arbitrary CSS', () => {
  assert.equal(slugSchema.safeParse('../other-school').success, false);
  assert.equal(slugSchema.safeParse('sample-school').success, true);
  const parsed = brandSchema.parse({ slug: 'sample', displayName: 'Sample', brandColor: '#385347', timezone: 'Asia/Kolkata', locale: 'en-IN', records: ['ignore'] });
  assert.equal('records' in parsed, false);
  assert.equal(brandSchema.safeParse({ ...parsed, brandColor: 'url(https://unsafe.example)' }).success, false);
});
test('readable accent preserves a dark brand and rejects low contrast or invalid values', () => {
  assert.equal(readableAccent('#122024'), '#122024');
  assert.equal(readableAccent('#ffff00'), '#385347');
  assert.equal(readableAccent('#zzzzzz'), '#385347');
});
test('encrypted session is purpose-bound, tamper-resistant and expiry-bound', async () => {
  const key = sessionKey(Buffer.alloc(32, 71).toString('base64url'));
  assert.throws(() => sessionKey('weak'));
  const input = { accessToken: 'credential-value' };
  const session = await seal(input, 'session', 300, key);
  assert.equal(session.includes(input.accessToken), false);
  assert.deepEqual(await unseal(session, 'session', key, sessionSchema), input);
  assert.equal(await unseal(session, 'flow', key, sessionSchema), null);
  const split = session.split('.');
  split[3] = (split[3][0] === 'A' ? 'B' : 'A') + split[3].slice(1);
  assert.equal(await unseal(split.join('.'), 'session', key, sessionSchema), null);
  assert.equal(await unseal(await seal(input, 'session', -60, key), 'session', key, sessionSchema), null);
});

test('branding settings reject invalid revision and keep publication private', () => {
  const input = { slug: 'sample-school', displayName: ' Sample ', brandColor: '#385347', timezone: 'Asia/Kolkata', locale: 'en-IN', publicEnabled: false };
  const admin = brandConfigurationSchema.parse({ ...input, brandRevision: 4 });
  assert.equal(admin.publicEnabled, false);
  const publiclyExposed = brandSchema.parse(admin);
  assert.equal('brandRevision' in publiclyExposed, false);
  assert.equal('publicEnabled' in publiclyExposed, false);
  const valid = reviseBrandSchema.parse({ ...input, expectedRevision: '4' });
  assert.equal(valid.displayName, 'Sample');
  assert.equal(valid.expectedRevision, 4);
  assert.equal(valid.publicEnabled, false);
  for (const value of [null, '', '-1', '3.1', '+2', '04', '9007199254740991']) {
    assert.equal(reviseBrandSchema.safeParse({ ...input, expectedRevision: value }).success, false);
  }
});

test('role saving excludes protected, duplicate and unheld permissions', () => {
  const manage = 'schools.roles.manage';
  assert.equal(canEditRole([manage, 'students.read'], ['students.read']), true);
  assert.equal(canEditRole([manage, 'students.read'], ['students.create']), false);
  assert.equal(canEditRole([manage, 'students.read'], [manage]), false);
  assert.equal(canEditRole(['students.read'], []), false);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: [manage] }).success, false);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: ['students.read', 'students.read'] }).success, false);
  assert.equal(reviseRoleSchema.parse({ label: ' New role ', permissions: ['students.read'], expectedRevision: '1' }).expectedRevision, 1);
});

test('role assignments preserve exact identity subjects and restrict operations', () => {
  assert.deepEqual(roleAssignmentSchema.parse({ subject: 'Exact-Subject', operation: 'revoke' }), { subject: 'Exact-Subject', operation: 'revoke' });
  for (const subject of ['', ' misleading ', ' ', 'line\nfeed', 'x'.repeat(256)]) {
    assert.equal(roleAssignmentSchema.safeParse({ subject, operation: 'grant' }).success, false);
  }
  assert.equal(roleAssignmentSchema.safeParse({ subject: 'Exact-Subject', operation: 'provision' }).success, false);
});

test('academic inputs validate real dates, date order and section names', () => {
  const input = { label: 'School year', startsOn: '2028-02-29', endsOn: '2028-12-31' };
  assert.equal(newAcademicYearSchema.safeParse(input).success, true);
  for (const startsOn of ['2027-02-29', '2028-13-01', '1900-02-29', '1899-12-31']) {
    assert.equal(newAcademicYearSchema.safeParse({ ...input, startsOn }).success, false);
  }
  assert.equal(newAcademicYearSchema.safeParse({ ...input, endsOn: '2028-02-28' }).success, false);
  assert.equal(newAcademicClassSchema.safeParse({ label: 'Grade 5', section: '  ' }).success, false);
});

test('attendance needs academic and student access and validates statuses/revisions', () => {
  assert.equal(canAccessAttendance(['attendance.read', 'students.read', 'academics.read']), true);
  assert.equal(canAccessAttendance(['attendance.manage', 'students.read', 'academics.read']), false);
  assert.equal(canAccessAttendance(['attendance.read', 'academics.read']), false);
  assert.equal(attendanceDateSchema.safeParse('2026-02-29').success, false);
  assert.equal(attendanceInputSchema.parse({ status: 'EXCUSED', expectedRevision: '0' }).expectedRevision, 0);
  assert.equal(attendanceInputSchema.safeParse({ status: 'UNKNOWN', expectedRevision: '0' }).success, false);
  assert.equal(attendanceInputSchema.safeParse({ status: 'LATE', expectedRevision: '-1' }).success, false);
});

test('attendance roster distinguishes an unmarked student from a saved revision', () => {
  const row = { studentId: 'f4140406-c255-4030-832e-9e09760a5dbc', studentNumber: 'CASE-1', displayName: 'Synthetic Learner' };
  assert.equal(attendanceRosterRowSchema.safeParse({ ...row, status: null, revision: null }).success, true);
  assert.equal(attendanceRosterRowSchema.safeParse({ ...row, status: 'PRESENT', revision: 1 }).success, true);
  assert.equal(attendanceRosterRowSchema.safeParse({ ...row, status: 'PRESENT', revision: null }).success, false);
  assert.equal(attendanceRosterRowSchema.safeParse({ ...row, status: null, revision: 1 }).success, false);
});

test('member list carries only exact subjects and validates the page cursor', () => {
  assert.deepEqual(schoolMemberSchema.parse({ subject: 'eXaCt-ID', name: 'Omit', email: 'omit@example.test' }), { subject: 'eXaCt-ID' });
  assert.equal(schoolMemberSubject.safeParse(' ').success, false);
  assert.equal(schoolMemberSubject.safeParse('!').success, true);
  assert.equal(schoolMemberSubject.safeParse('Y'.repeat(256)).success, false);
});
