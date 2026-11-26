import { test } from 'node:test';
import assert from 'node:assert/strict';
import { platformAccessSchema, provisionedSchoolSchema, provisionSchoolSchema } from '../lib/platform-contracts.ts';

test('platform can only initialize a private school and a precisely scoped owner credential', () => {
  const input = { slug: 'fixture-school', displayName: ' Fixture school ', brandColor: '#385347', timezone: 'Asia/Kolkata',
    locale: 'en-IN', ownerEmail: 'owner.fixture@example.test', publicEnabled: true };
  assert.equal(Object.hasOwn(provisionSchoolSchema.parse(input), 'publicEnabled'), false);
  assert.equal(provisionSchoolSchema.safeParse({ ...input, slug: 'Upper Case' }).success, false);
  assert.equal(platformAccessSchema.safeParse({ canProvision: false }).success, false);
  const receipt = {
    id: '56a96001-6125-4a35-9b90-103856790a37', slug: input.slug, displayName: 'Fixture school', publicEnabled: false,
    ownerInvitation: { id: '72715310-0102-4a79-af92-9707c34ab893', expiresAt: '2026-11-27T13:15:00Z', token: 'Z'.repeat(43) },
  };
  assert.deepEqual(provisionedSchoolSchema.parse(receipt), receipt);
  assert.equal(provisionedSchoolSchema.safeParse({ ...receipt, publicEnabled: true }).success, false);
  assert.equal(provisionedSchoolSchema.safeParse({ ...receipt, ownerInvitation: { ...receipt.ownerInvitation, token: 'short' } }).success, false);
});
