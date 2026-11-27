import assert from 'node:assert/strict';
import { test } from 'node:test';
import { moduleKeySchema, moduleSettingsSchema, schoolModuleLabel } from '../lib/school-module-contracts.ts';

test('mixed authoritative module keys keep the complete settings response usable', () => {
  const rows = ['attendance', 'library_reservations', 'event_registration', 'staff-leave']
    .map(key => ({key, enabled:false, revision:0}));
  assert.deepEqual(moduleSettingsSchema.parse(rows), rows);
  assert.equal(schoolModuleLabel('event_registration'), 'Event Registration');
  assert.equal(schoolModuleLabel('library_reservations'), 'Library Reservations');
  assert.equal(schoolModuleLabel('staff-leave'), 'Staff Leave');
});

test('unsafe settings paths are rejected before any call', () => {
  for (const key of ['../attendance','a/b','a%2fb','a?b','a b','A','_internal','a'.repeat(41)])
    assert.equal(moduleKeySchema.safeParse(key).success, false, key);
});
