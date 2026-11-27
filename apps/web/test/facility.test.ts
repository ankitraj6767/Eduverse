import { test } from 'node:test';
import assert from 'node:assert/strict';
import { canFacilityWrite, facilityCaps, facilityDraft, facilityQuery, facilityReceipt, facilityReservation } from '../lib/facility-contracts.ts';
import { facilityTimeText, validFacilityOffsets, validFacilitySchedule, verifyFacilityBooking } from '../lib/facility-time.ts';
import { openFacility, sealFacility } from '../lib/facility-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '18fb5383-c059-4782-b33f-052a73d8f850';
const category = '09cbfc22-552a-4300-9ec3-000000000001';
const facility = 'cb0670ce-3647-4a76-8cbd-000000000001';
const operation = 'd92df70e-6642-4c3f-8c40-000000000001';
const zone = 'America/New_York';
const day = '2027-11-07';
const startsAt = day + 'T01:45:00-04:00';
const endsAt = day + 'T01:15:00-05:00';

test('facility offsets are exact for spring gaps, repeated hours and non-hour zones', () => {
  assert.deepEqual(validFacilityOffsets('2027-03-14', '02:30', zone), []);
  assert.deepEqual(validFacilityOffsets(day, '01:30', zone), ['-04:00', '-05:00']);
  assert.deepEqual(validFacilityOffsets(day, '03:30', zone), ['-05:00']);
  assert.deepEqual(validFacilityOffsets(day, '03:30', 'Asia/Kathmandu'), ['+05:45']);
  assert.deepEqual(validFacilityOffsets('2027-04-04', '01:45', 'Australia/Lord_Howe'), ['+11:00', '+10:30']);
  assert.equal(verifyFacilityBooking(startsAt, endsAt, '2027-10-01', zone), true);
  assert.equal(verifyFacilityBooking(startsAt, endsAt.replace('-05:00','-04:00'), '2027-10-01', zone), false);
  assert.equal(verifyFacilityBooking('2027-03-14T02:15:00-05:00', '2027-03-14T04:00:00-04:00', '2027-03-01', zone), false);
  assert.equal(verifyFacilityBooking(day+'T23:30:00-05:00','2027-11-08T00:00:00-05:00','2027-10-01', zone), true);
  assert.equal(verifyFacilityBooking(day+'T23:30:00-05:00','2027-11-08T00:15:00-05:00','2027-10-01', zone), false);
});
test('facility schedule validates school-local window and never reinterprets stored booking offsets', () => {
  assert.equal(validFacilitySchedule('2027-10-01','2027-09-01','2027-10-01'), true);
  assert.equal(validFacilitySchedule('2027-10-01','2027-09-01','2027-10-02'), false);
  assert.equal(facilityTimeText(startsAt, zone), '2027-11-07 01:45 UTC-04:00 (America/New_York)');
  const publicRow = { id: operation, startsAt, endsAt, timezone: zone, state:'BOOKED', revision:0 };
  assert.deepEqual(facilityReservation.parse({ ...publicRow, owner:'ignored', title:'ignored' }), publicRow);
  assert.deepEqual(facilityReceipt.parse({ id: operation, revision:0, email:'ignored' }), { id: operation, revision:0 });
  assert.equal(facilityDraft.safeParse({kind:'book', category, facility, startsAt, endsAt, title:'not accepted'}).success, false);
});
test('independent capability model and sealed exact review protect replay', async () => {
  const caps = facilityCaps.parse({ canReadCatalogue:false, canManageCatalogue:false, canReadReservations:false,
    canBook:true, canManageReservations:false, timezone:zone, schoolToday:day });
  assert.equal(canFacilityWrite(caps,'book'), true);
  assert.equal(canFacilityWrite(caps,'cancel'), true);
  assert.equal(canFacilityWrite(caps,'category-new'), false);
  const key = new Uint8Array(32).fill(66);
  const review = { kind:'review', change:{kind:'book', category, facility, startsAt, endsAt, operation} } as const;
  const seal = await sealFacility(key,'first',school,review);
  assert.ok(!seal.includes(operation) && !seal.includes(startsAt));
  assert.deepEqual(await openFacility(key,seal,'first',school),review);
  assert.equal(await openFacility(key,seal,'second',school),null);
  assert.equal(await openFacility(key,seal,'first',foreign),null);
  assert.equal(facilityQuery.safeParse({ facility, category }).success,false);
});
