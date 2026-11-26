import { test } from 'node:test';
import assert from 'node:assert/strict';
import { calendarAudience, calendarEventSchema, calendarStateInput, calendarTransitions, calendarWindowSchema, newCalendarEventSchema } from '../lib/calendar-event-contracts.ts';

const yearId = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const event = { yearId, classId: null, title: '<b>School closure</b>', kind: 'CLOSURE', startsOn: '2028-02-29', endsOn: '2028-03-01' };
test('calendar windows and event dates are real local dates and bounded', () => {
  assert.equal(calendarWindowSchema.safeParse({ from: '2024-01-01', to: '2025-01-01' }).success, true);
  assert.equal(calendarWindowSchema.safeParse({ from: '2024-01-01', to: '2025-01-02' }).success, false);
  assert.equal(calendarWindowSchema.safeParse({ from: '2024-02-29', to: '2024-02-28' }).success, false);
  assert.equal(calendarWindowSchema.safeParse({ from: '2025-02-29', to: '2025-03-01' }).success, false);
  assert.equal(newCalendarEventSchema.safeParse({ ...event, title: 'Hidden\u202EControl' }).success, false);
  assert.equal(newCalendarEventSchema.safeParse({ ...event, classId: 'school' }).success, false);
  assert.deepEqual(newCalendarEventSchema.parse({ ...event, title: ' ' + event.title + ' ' }), event);
});
test('calendar transitions are exact, revision-safe and cancellation is terminal', () => {
  const draft = calendarEventSchema.parse({ ...event, id: yearId, state: 'DRAFT', revision: 0, privateExtra: 'ignore' });
  assert.equal('privateExtra' in draft, false);
  assert.equal(calendarAudience(draft), 'School-wide');
  assert.equal(calendarAudience(calendarEventSchema.parse({ ...draft, classId: yearId, classLabel: 'Grade 4', section: 'C' })),
    'Class-specific: Grade 4 · Section C');
  assert.deepEqual(calendarTransitions(draft), ['PUBLISHED', 'CANCELLED']);
  assert.deepEqual(calendarTransitions({ ...draft, state: 'PUBLISHED' }), ['DRAFT', 'CANCELLED']);
  assert.deepEqual(calendarTransitions({ ...draft, state: 'CANCELLED' }), []);
  assert.deepEqual(calendarTransitions({ ...draft, revision: Number.MAX_SAFE_INTEGER }), []);
  assert.equal(calendarStateInput.safeParse({ state: 'PUBLISHED', expectedRevision: '9007199254740991' }).success, false);
  assert.equal(calendarStateInput.safeParse({ state: 'WITHDRAW', expectedRevision: '0' }).success, false);
});
