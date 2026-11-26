import assert from 'node:assert/strict';
import test from 'node:test';
import { memberTransportTripQuery, memberTripWindow, withinMemberTripWindow, privateTransportTrip,
  exactTransportTripDay, memberTransportTrips } from '../lib/member-transport-trip-contracts.ts';
import { openTransportTripSelection, sealTransportTripSelection } from '../lib/member-transport-trip-ticket.ts';
import { sealTransportSelection } from '../lib/member-transport-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const other = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const row = { serviceOn: '2024-02-28', routeLabel: 'Fixture route', stopLabel: 'Old recorded stop',
  direction: 'PICKUP', state: 'ENDED', attendance: 'BOARDED', scheduledTime: '07:25', timezone: 'Asia/Kolkata' };

test('only exact day rows and authoritative 31-day windows validate', () => {
  const window = memberTripWindow.parse({ schoolToday: '2024-03-02', earliestDay: '2024-01-31', timezone: 'Asia/Kolkata' });
  assert.ok(withinMemberTripWindow(window, '2024-01-31'));
  assert.ok(withinMemberTripWindow(window, '2024-03-02'));
  assert.ok(!withinMemberTripWindow(window, '2024-03-03'));
  assert.ok(!withinMemberTripWindow(window, '2024-01-30'));
  assert.ok(!memberTripWindow.safeParse({ ...window, earliestDay: '2024-02-01' }).success);
  assert.deepEqual(privateTransportTrip.parse({ ...row, studentId: child, routeId: other, eventTimestamp: 'irrelevant' }), row);
  assert.ok(exactTransportTripDay(memberTransportTrips.parse([row]), '2024-02-28'));
  assert.ok(!exactTransportTripDay(memberTransportTrips.parse([row]), '2024-02-29'));
  assert.ok(!privateTransportTrip.safeParse({ ...row, scheduledTime: '24:01' }).success);
  assert.ok(!privateTransportTrip.safeParse({ ...row, state: 'READY' }).success);
  assert.ok(!memberTransportTrips.safeParse(Array.from({ length: 101 }, () => row)).success);
});
test('opaque history scopes reject raw IDs and cannot be replayed as a different school, account, or feature', async () => {
  const key = Buffer.alloc(32, 193), token = 'local synthetic account';
  const ticket = await sealTransportTripSelection(key, token, school, { kind: 'child', studentId: child, after: other });
  assert.ok(!ticket.includes(child) && !ticket.includes(other));
  assert.deepEqual(await openTransportTripSelection(key, ticket, token, school), { kind: 'child', studentId: child, after: other });
  assert.equal(await openTransportTripSelection(key, ticket, token + 'x', school), null);
  assert.equal(await openTransportTripSelection(key, ticket, token, other), null);
  const stopTicket = await sealTransportSelection(key, token, school, { kind: 'child', studentId: child });
  assert.equal(await openTransportTripSelection(key, stopTicket, token, school), null);
  assert.ok(!memberTransportTripQuery.safeParse({ day: '2024-02-28' }).success);
  assert.ok(!memberTransportTripQuery.safeParse({ view: 'children', child, day: '2024-02-28' }).success);
  assert.ok(memberTransportTripQuery.safeParse({ view: 'children', selection: ticket, day: '2024-02-28' }).success);
});
