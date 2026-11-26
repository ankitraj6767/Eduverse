import { test } from 'node:test';
import assert from 'node:assert/strict';
import { childSchema, guardianEmailSchema, guardianInviteSchema, guardianLinkSchema } from '../lib/guardian-contracts.ts';

test('guardian views expose only linked names or verified identities, and invitation codes are bounded', () => {
  const studentId = '2549d821-b379-45b5-8185-b5037e7d7b74';
  assert.deepEqual(childSchema.parse({ studentId, displayName: 'Linked learner', studentNumber: 'not exposed' }),
    { studentId, displayName: 'Linked learner' });
  const verified = { subject: 'opaque-subject', verifiedAt: '2026-11-26T07:20:00Z' };
  assert.deepEqual(guardianLinkSchema.parse({ ...verified, email: 'not-exposed@example.test' }), verified);
  assert.equal(guardianInviteSchema.safeParse({ id: studentId, expiresAt: verified.verifiedAt, token: 'A'.repeat(43) }).success, true);
  assert.equal(guardianInviteSchema.safeParse({ id: studentId, expiresAt: verified.verifiedAt, token: 'short' }).success, false);
  assert.equal(guardianEmailSchema.safeParse('invalid-email').success, false);
});
