import { test } from 'node:test';
import assert from 'node:assert/strict';
import { studentAccountEmailSchema, studentAccountInviteSchema, studentAccountLinkSchema, studentAccountOperationSchema } from '../lib/student-account-contracts.ts';

const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const instant = '2026-11-26T09:00:00Z';
test('student account view excludes contact address and verifies private invite and operation shapes', () => {
  assert.deepEqual(studentAccountLinkSchema.parse({ subject: 'fixture-account', linkedAt: instant, active: false, email: 'do-not-display@example.test' }),
    { subject: 'fixture-account', linkedAt: instant, active: false });
  assert.equal(studentAccountInviteSchema.safeParse({ id, token: 'S'.repeat(43), expiresAt: instant }).success, true);
  assert.equal(studentAccountInviteSchema.safeParse({ id, token: 'S'.repeat(42), expiresAt: instant }).success, false);
  assert.equal(studentAccountOperationSchema.safeParse({ kind: 'revoke-invite', inviteId: '../private' }).success, false);
  assert.equal(studentAccountOperationSchema.safeParse({ kind: 'link-other-account', subject: 'unknown' }).success, false);
  assert.equal(studentAccountEmailSchema.safeParse('not-an-email').success, false);
});
