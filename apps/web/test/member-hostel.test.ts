import assert from 'node:assert/strict';
import test from 'node:test';
import { memberHostelAllocation, memberHostelQuery, memberHostelUrl } from '../lib/member-hostel-contracts.ts';
import { openHostelSelection, sealHostelSelection } from '../lib/member-hostel-ticket.ts';
import { sealTransportSelection } from '../lib/member-transport-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const other = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const row = { buildingLabel: 'Fixture building', roomLabel: '<b>Fixture room</b>', bedCode: 'BED_A-1', allocatedOn: '2026-11-26' };
test('members see only labels, a canonical bed code and the school-local allocation date', () => {
  const output = memberHostelAllocation.parse({ ...row, roomId: other, studentId: child, roommates: ['Private'], address: 'Private' });
  assert.deepEqual(output, row);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, bedCode: 'A.1' }).success);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, allocatedOn: '2026-11-26T00:00:00Z' }).success);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, roomLabel: '\u0000X' }).success);
});
test('opaque child room selection is tenant/session/purpose bound and raw learner navigation is rejected', async () => {
  const key = Buffer.alloc(32, 112), token = 'local synthetic boarding member';
  const selection = { kind: 'child' as const, studentId: child, after: other };
  const ticket = await sealHostelSelection(key, token, school, selection);
  assert.ok(!ticket.includes(child) && !ticket.includes(other));
  assert.deepEqual(await openHostelSelection(key, ticket, token, school), selection);
  assert.equal(await openHostelSelection(key, ticket, token + '2', school), null);
  assert.equal(await openHostelSelection(key, ticket, token, other), null);
  assert.equal(await openHostelSelection(key, await sealTransportSelection(key, token, school, selection), token, school), null);
  assert.ok(!memberHostelQuery.safeParse({ view: 'children', child }).success);
  assert.ok(!memberHostelQuery.safeParse({ view: 'self', selection: ticket }).success);
  assert.ok(memberHostelQuery.safeParse({ view: 'children', selection: ticket }).success);
  assert.equal(memberHostelUrl(school, 'children', ticket), '/workspace/' + school + '/my-hostel?view=children&selection=' + ticket);
});
