import assert from 'node:assert/strict';
import test from 'node:test';
import { conferenceConfirmation, matchesConferenceOutcome, memberConferenceSlot, memberConferenceBooking, memberConferenceBookingPage, memberConferenceQuery,
  orderedConferencePage, showConferenceTime, type MemberConferenceReview } from '../lib/member-conference-contracts.ts';
import { openMemberConference, sealMemberConference } from '../lib/member-conference-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const resource = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const booked = '8adde264-88af-4125-9f03-cba0f06cc310';
const item = { id: resource, label: 'Fixture slot', facilitatorLabel: '<b>Fixture facilitator</b>',
  startsAt: '2026-11-27T10:00:00Z', endsAt: '2026-11-27T10:15:00Z', timezone: 'Asia/Kolkata' };
test('reviewed school-local times are bounded, use exact ranges and distinguish ambiguous time offsets', () => {
  assert.deepEqual(memberConferenceSlot.parse({ ...item, guardianSubject: 'omit', classId: resource, url: 'omit' }), item);
  assert.ok(!memberConferenceSlot.safeParse({ ...item, endsAt: item.startsAt }).success);
  assert.ok(!memberConferenceSlot.safeParse({ ...item, timezone: 'DefaultLocal' }).success);
  assert.match(showConferenceTime(item.startsAt, item.timezone), /15:30.*GMT\+5:30/);
  assert.match(showConferenceTime(item.startsAt, 'UTC+05:30'), /15:30.*GMT\+5:30/);
  assert.notEqual(showConferenceTime('2026-11-01T05:30:00Z', 'America/New_York'), showConferenceTime('2026-11-01T06:30:00Z', 'America/New_York'));
});
test('book/cancel acknowledgments verify active state, exact details and cancellation identity', () => {
  const review: MemberConferenceReview = { kind: 'review', child, operation: 'book', item };
  assert.ok(matchesConferenceOutcome(review, { ...item, active: true, canCancel: true, id: booked }));
  assert.ok(!matchesConferenceOutcome(review, { ...item, active: false, canCancel: false, id: booked }));
  assert.ok(!matchesConferenceOutcome(review, { ...item, startsAt: '2026-11-27T10:00:00.00001Z', active: true, canCancel: true, id: booked }));
  assert.ok(!matchesConferenceOutcome(review, { ...item, timezone: 'UTC', active: true, canCancel: true, id: booked }));
  assert.ok(matchesConferenceOutcome({ ...review, operation: 'cancel' }, { ...item, active: false, canCancel: false }));
  assert.ok(!matchesConferenceOutcome({ ...review, operation: 'cancel' }, { ...item, active: false, canCancel: false, id: booked }));
  assert.equal(memberConferenceBookingPage.safeParse([{ ...item, active: false, canCancel: false }]).success, false);
  assert.ok(!orderedConferencePage([item, item]));
});
test('an opaque review cannot be replayed by another session/tenant; raw IDs and unconfirmed actions fail closed', async () => {
  const secret = Buffer.alloc(32, 175), token = 'synthetic parent account access';
  const review: MemberConferenceReview = { kind: 'review', child, operation: 'book', item };
  const ticket = await sealMemberConference(secret, token, school, review);
  assert.ok(!ticket.includes(child) && !ticket.includes(resource) && !ticket.includes(item.label));
  assert.deepEqual(await openMemberConference(secret, ticket, token, school), review);
  assert.equal(await openMemberConference(secret, ticket, token + 'x', school), null);
  assert.equal(await openMemberConference(secret, ticket, token, booked), null);
  assert.ok(!memberConferenceQuery.safeParse({ child, slot: resource }).success);
  assert.ok(!conferenceConfirmation.safeParse({ school, selection: ticket, confirmed: false }).success);
  assert.ok(!conferenceConfirmation.safeParse({ school, selection: ticket, confirmed: true, child }).success);
});

test('the backend capability distinguishes ongoing active bookings from cancellable ones', () => {
  assert.equal(memberConferenceBookingPage.parse([{ ...item, active: true, canCancel: false }])[0].canCancel, false);
  assert.equal(memberConferenceBookingPage.parse([{ ...item, active: true, canCancel: true }])[0].canCancel, true);
  assert.ok(!memberConferenceBooking.safeParse({ ...item, active: false, canCancel: true }).success);
  assert.ok(!memberConferenceBooking.safeParse({ ...item, active: true }).success);
});
