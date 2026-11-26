import assert from 'node:assert/strict';
import test from 'node:test';
import { chooseCalendarRange, inCalendarRange, personalCalendarUrl, publishedCalendarEvent } from '../lib/my-calendar-contracts.ts';

const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
test('calendar requires explicit school-local date bounds and only canonical cursors', () => {
  assert.equal(chooseCalendarRange({}).kind, 'empty');
  for (const value of [{ from: '2024-02-29' }, { after: id }, { from: '2025-02-29', to: '2025-03-05' },
    { from: '2025-03-06', to: '2025-03-05' }, { from: '2024-02-29', to: '2025-03-02' },
    { from: ['2024-02-29', '2024-03-01'], to: '2025-03-01' }]) assert.equal(chooseCalendarRange(value).kind, 'invalid');
  const result = chooseCalendarRange({ from: '2024-02-29', to: '2025-03-01', after: id });
  assert.equal(result.kind, 'valid');
  if (result.kind === 'valid') assert.equal(new URL(personalCalendarUrl(id, result.range), 'https://example.test').searchParams.get('after'), id);
});
test('personal projection strips school, class, state and other private fields and preserves overlap boundaries', () => {
  const info = { id, title: 'Holiday', kind: 'CLOSURE', startsOn: '2026-02-04', endsOn: '2026-02-06', classLabel: 'Grade 2', section: 'B' };
  const row = publishedCalendarEvent.parse({ ...info, state: 'PUBLISHED', classId: id, yearId: id, studentName: 'Never exposed' });
  assert.deepEqual(row, info);
  assert.equal(inCalendarRange(row, { from: '2026-02-06', to: '2026-03-01' }), true);
  assert.equal(inCalendarRange(row, { from: '2026-02-07', to: '2026-03-01' }), false);
  assert.equal(publishedCalendarEvent.safeParse({ ...info, section: null }).success, false);
});
