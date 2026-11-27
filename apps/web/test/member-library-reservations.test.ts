import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  memberLibraryReservation, memberLibraryReservationCapability, memberLibraryReservationReceipt, libraryReservationConfirm,
  libraryReservationQuery, canCancelLibraryReservation, orderedLibraryReservations,
} from '../lib/member-library-reservation-contracts.ts';
import { openLibraryReservation, sealLibraryReservation } from '../lib/member-library-reservation-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const otherSchool = '18fb5383-c059-4782-b33f-052a73d8f850';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const book = '77f319f7-0dc6-4608-adab-090000000001';
const id = '1ded01ff-6fe7-443a-83ef-000000000001';
const operation = '1ded01ff-6fe7-443a-83ef-000000000002';
const active = { id, bookId:book, title:'Synthetic title', state:'READY', position:1, expiresOn:'2026-12-04', revision:0 };
test('member queue uses reported position and strips unrelated identities', () => {
  const ready = memberLibraryReservation.parse({ ...active, child, staffName:'ignored' });
  assert.deepEqual(ready, active);
  assert.equal(canCancelLibraryReservation(ready), true);
  assert.equal(memberLibraryReservation.safeParse({ ...active, position:null }).success, false);
  assert.equal(memberLibraryReservation.safeParse({ ...active, state:'WAITING', position:null }).success, true);
  assert.equal(memberLibraryReservation.safeParse({ ...active, state:'EXPIRED', position:null }).success, true);
  const terminal = memberLibraryReservation.parse({ ...active, state:'CANCELLED', position:null, revision:1 });
  assert.equal(canCancelLibraryReservation(terminal), false);
  assert.equal(orderedLibraryReservations([ready], id), false);
  assert.deepEqual(memberLibraryReservationReceipt.parse({ ...active, studentId:child }), { id, revision:0 });
});
test('learner and exact linked guardian flags are separate and default-off is explicit', () => {
  assert.deepEqual(memberLibraryReservationCapability.parse({ enabled:false, canReadLinkedChildren:true }),
    { enabled:false, canReadLinkedChildren:true });
  assert.equal(memberLibraryReservationCapability.safeParse({ enabled:true }).success, false);
  assert.equal(libraryReservationQuery.safeParse({ book, child, reservation:id }).success, false);
});
test('the reviewed hold is opaque and tied to exact school and session', async () => {
  const key = new Uint8Array(32).fill(63);
  const review = { kind:'review-reserve', book, operation } as const;
  const token = await sealLibraryReservation(key,'learner-session',school,review);
  assert.ok(!token.includes(book) && !token.includes(operation));
  assert.deepEqual(await openLibraryReservation(key,token,'learner-session',school),review);
  assert.equal(await openLibraryReservation(key,token,'guardian-session',school),null);
  assert.equal(await openLibraryReservation(key,token,'learner-session',otherSchool),null);
  assert.equal(libraryReservationConfirm.safeParse({ school, selection:token, confirmed:false }).success,false);
});
