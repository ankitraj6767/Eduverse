import assert from 'node:assert/strict';
import test from 'node:test';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { memberTransportQuery, memberTransportStop, memberTransportUrl } from '../lib/member-transport-contracts.ts';
import { openTransportSelection, sealTransportSelection } from '../lib/member-transport-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const other = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const token = 'synthetic-access-session-one';
const key = Buffer.alloc(32, 97);
test('transport data retains only the exact stop and valid school-local schedule fields', () => {
  const row = { routeLabel: '<b>Literal</b>', stopLabel: 'Fixture stop', pickup: '08:04', dropOff: null, timezone: 'Asia/Kolkata' };
  assert.deepEqual(memberTransportStop.parse({ ...row, routeId: child, studentId: child, mapUrl: 'https://example.invalid' }), row);
  assert.equal(memberTransportStop.safeParse({ ...row, stopLabel: 'स्‍थान' }).success, true);
  assert.equal(memberTransportStop.safeParse({ ...row, pickup: '24:00' }).success, false);
  assert.equal(memberTransportStop.safeParse({ ...row, pickup: null }).success, false);
  assert.equal(memberTransportStop.safeParse({ ...row, pickup: '8:00', dropOff: '16:15' }).success, false);
  assert.equal(memberTransportStop.safeParse({ ...row, timezone: 'https://example.invalid?a=b' }).success, false);
});
test('guardian selectors stay opaque and are exact tenant/session bound, integrity checked and time limited', async () => {
  const selection = { kind: 'child' as const, studentId: child, after: other };
  const ticket = await sealTransportSelection(key, token, school, selection);
  assert.ok(!ticket.includes(child) && !ticket.includes(other) && !ticket.includes(token));
  assert.deepEqual(await openTransportSelection(key, ticket, token, school), selection);
  assert.equal(await openTransportSelection(key, ticket, token + '2', school), null);
  assert.equal(await openTransportSelection(key, ticket, token, other), null);
  assert.equal(await openTransportSelection(Buffer.alloc(32, 5), ticket, token, school), null);
  const parts = ticket.split('.');
  parts[3] = (parts[3][0] === 'A' ? 'B' : 'A') + parts[3].slice(1);
  assert.equal(await openTransportSelection(key, parts.join('.'), token, school), null);
  const payload = (await jwtDecrypt(ticket, key)).payload;
  const expired = await new EncryptJWT(payload).setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuedAt(Math.floor(Date.now()/1000)-601).setExpirationTime(Math.floor(Date.now()/1000)-1).encrypt(key);
  assert.equal(await openTransportSelection(key, expired, token, school), null);
  assert.equal(memberTransportQuery.safeParse({ view: 'self', selection: ticket }).success, false);
  assert.equal(memberTransportQuery.safeParse({ view: 'children', child }).success, false);
  assert.equal(memberTransportQuery.safeParse({ view: 'children', selection: ticket }).success, true);
  assert.equal(memberTransportUrl(school, 'children', ticket),
    '/workspace/' + school + '/my-transport?view=children&selection=' + ticket);
});
