import assert from 'node:assert/strict';
import {test} from 'node:test';
import {RESERVATIONS_STAFF_MANAGE,RESERVATIONS_STAFF_READ,reservationQueueQuery,reservationRevisionInput,reservationStaffGrants,
  sameReviewedReservation,staffQueueReservation,staffReservationCapability,staffReservationPath,staffReservationReceipt}
  from '../lib/staff-library-reservation-contracts.ts';
const school='3b7c88ca-befe-4393-81e8-352f27aa03a2',book='b4c7274b-5dea-4239-a878-d646570955dd';
const id='11286635-08ba-45f0-8b7f-3c69369ec6c1',studentId='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f';
const row={id,studentId,cursor:50,position:2,state:'WAITING' as const,expiresOn:'2026-12-03',revision:0 as const};
test('reservation grants do not follow ordinary library or loans permissions',()=>{
  const caps=staffReservationCapability.parse({canRead:true,canManage:true});
  assert.deepEqual(reservationStaffGrants(['library.read','library.loans.manage'],caps),{canRead:false,canManage:false});
  assert.deepEqual(reservationStaffGrants([RESERVATIONS_STAFF_READ],caps),{canRead:true,canManage:false});
  assert.deepEqual(reservationStaffGrants([RESERVATIONS_STAFF_MANAGE],caps),{canRead:false,canManage:true});
});
test('live queue exposes only an exact borrower reference and distinct stable cursor',()=>{
  assert(staffQueueReservation.safeParse(row).success);
  assert(!staffQueueReservation.safeParse({...row,state:'CANCELLED'}).success);
  assert(!staffQueueReservation.safeParse({...row,revision:1}).success);
  assert(!staffQueueReservation.safeParse({...row,studentName:'excluded name'}).success);
  assert(!staffQueueReservation.safeParse({...row,position:51}).success);
  assert.equal(staffReservationPath(school,book,row.cursor),'/workspace/'+school+'/library-reservations/'+book+'?after=50');
  assert(!reservationQueueQuery.safeParse({after:['1','2']}).success);
  assert(!reservationRevisionInput.safeParse('1.0').success);
});
test('guided cancellation must reprove just-reviewed queue details; receipt retains no borrower fields',()=>{
  assert(sameReviewedReservation(row,{...row}));
  assert(!sameReviewedReservation(row,{...row,state:'READY'}));
  assert(!sameReviewedReservation(row,{...row,position:1}));
  assert(!sameReviewedReservation(row,{...row,studentId:book}));
  assert(staffReservationReceipt.safeParse({id,revision:1}).success);
  assert(!staffReservationReceipt.safeParse({id,revision:1,studentId}).success);
});
