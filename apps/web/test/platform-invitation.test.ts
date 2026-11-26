import { test } from 'node:test';
import assert from 'node:assert/strict';
import { rotateInputSchema, rotatedInvitationSchema } from '../lib/platform-invitation-contracts.ts';

test('owner-code replacement validates the exact school and does not accept an ownership transfer field', () => {
  const schoolId = 'a939faa8-5756-438d-906b-74bf3fc2160e';
  assert.deepEqual(rotateInputSchema.parse({ schoolId, email: ' owner.fixture@example.test ', newOwnerSubject: 'not allowed' }),
    { schoolId, email: 'owner.fixture@example.test' });
  assert.equal(rotateInputSchema.safeParse({ schoolId: 'not a uuid', email: 'owner.fixture@example.test' }).success, false);
  assert.equal(rotatedInvitationSchema.safeParse({ id: schoolId, expiresAt: '2026-11-27T13:15:00Z', token: 'short' }).success, false);
});
