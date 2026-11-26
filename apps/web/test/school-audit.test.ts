import assert from 'node:assert/strict';
import { test } from 'node:test';
import { auditTimeLabel, auditWindowParams, auditWindowSchema, defaultAuditBounds, schoolAuditPageSchema, validAuditBound } from '../lib/school-audit-contracts.ts';

test('audit filters require an explicit offset and a valid real calendar time', () => {
  for (const input of ['2026-11-26T14:30', '2026-02-29T14:30Z', '2026-11-26T24:00:00Z',
    '2026-11-26T13:00:00-00:00', '2026-11-26T13:00:00+18:05', '2026-11-26T13:00:00+19:00'])
    assert.equal(validAuditBound(input), false);
  for (const input of ['2026-11-26T14:30+05:30', '2026-11-26T09:00:00Z', '2028-02-29T14:30:00-07:00'])
    assert.equal(validAuditBound(input), true);
});
test('audit range considers elapsed time and maintains an exclusive upper bound', () => {
  const from = '2026-01-01T09:00:00+05:30';
  assert(auditWindowSchema.safeParse({from, to: '2026-02-01T03:30:00Z', prefix: 'calendar.'}).success);
  for (const to of ['2026-02-01T03:30:01Z', '2026-01-01T03:30:00Z', '2026-01-01T03:29:59Z'])
    assert.equal(auditWindowSchema.safeParse({from, to}).success, false);
  assert.deepEqual(defaultAuditBounds(new Date('2026-11-26T02:03:04.123Z')), {from: '2026-11-19T02:03:05Z', to: '2026-11-26T02:03:05Z'});
});
test('audit limits category and opaque cursor; pagination retains the exact original selection', () => {
  const input = {from: '2026-11-25T09:00:00-03:00', to: '2026-11-26T14:30:00+05:30'};
  for (const extra of [{prefix: 'users.'}, {prefix: 'fees'}, {prefix: ['fees.', 'school.']},
    {after: '../private'}, {after: 'a'.repeat(129)}, {scope: 'fallback'}])
    assert.equal(auditWindowSchema.safeParse({...input, ...extra}).success, false);
  const parsed = auditWindowSchema.parse({...input, prefix: 'fees.', after: 'event_XYZ-9'});
  assert.deepEqual(Object.fromEntries(auditWindowParams(parsed)), {...input, prefix: 'fees.', after: 'event_XYZ-9'});
});
test('audit projection strips private identifiers and preserves exact UTC display', () => {
  const entry = {cursor: 'token_1', action: 'school.role.assigned', occurredAt: '2026-11-26T00:02:03.012377Z'};
  const extra = {...entry, actorSubject: 'private-actor', resourceId: 'private-resource', studentId: 'private-student'};
  assert.deepEqual(schoolAuditPageSchema.parse([extra]), [entry]);
  assert.equal(schoolAuditPageSchema.safeParse([entry, entry]).success, false);
  assert.equal(schoolAuditPageSchema.safeParse([{...entry, action: 'bad action <script>'}]).success, false);
  assert.equal(auditTimeLabel(entry.occurredAt), '2026-11-26 00:02:03.012377 UTC');
});
