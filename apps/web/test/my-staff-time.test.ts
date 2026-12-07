import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {oldestStaffTimeDay,staffTimeCapability,staffTimeDateAllowed,staffTimeLocalClock,staffTimeLocalDate,
  staffTimeReceipt,staffTimeReceiptMatches,staffTimeRecord,staffTimeRecordedInterval,type StaffTimeAttempt} from '../lib/my-staff-time-contracts.ts';
import {openOwnStaffTime,sealOwnStaffTime} from '../lib/my-staff-time-ticket.ts';

const school='f410e65c-ac9c-47a8-b6b2-000000000001';
const id='f410e65c-ac9c-47a8-b6b2-000000000002';
const operationId='f410e65c-ac9c-47a8-b6b2-000000000003';
const other='f410e65c-ac9c-47a8-b6b2-000000000004';
const day='2026-11-27',timezone='Asia/Kolkata';
const checkedInAt='2026-11-26T20:30:00Z',checkedOutAt='2026-11-27T10:30:00Z';

test('dates use the authoritative school date across months, years and leap days',()=>{
  assert.equal(oldestStaffTimeDay(day),'2026-10-28');
  assert.equal(oldestStaffTimeDay('2024-03-30'),'2024-02-29');
  assert.equal(oldestStaffTimeDay('2026-01-01'),'2025-12-02');
  assert.equal(staffTimeDateAllowed('2026-10-28',day),true);
  assert.equal(staffTimeDateAllowed('2026-10-27',day),false);
  assert.equal(staffTimeDateAllowed('2026-11-28',day),false);
  assert.equal(staffTimeDateAllowed('2026-02-30',day),false);
  assert.equal(staffTimeCapability.safeParse({enabled:true,schoolToday:day,timezone}).success,true);
  assert.equal(staffTimeCapability.safeParse({enabled:false,schoolToday:day,timezone}).success,false);
  assert.equal(staffTimeCapability.safeParse({enabled:true,schoolToday:day,timezone:'Invalid/Zone'}).success,false);
});

test('own exact records retain original zone and refuse cross-day or forged fields',()=>{
  const record={id,day,timezone,state:'CLOSED',checkedInAt,checkedOutAt};
  assert.deepEqual(staffTimeRecord.parse(record),record);
  assert.equal(staffTimeLocalDate(checkedInAt,timezone),day);
  assert.equal(staffTimeLocalClock(checkedInAt,timezone),'02:00:00 GMT+5:30');
  assert.equal(staffTimeLocalClock('2026-11-01T05:30:00Z','America/New_York'),'01:30:00 GMT-4');
  assert.equal(staffTimeLocalClock('2026-11-01T06:30:00Z','America/New_York'),'01:30:00 GMT-5');
  for(const unsafe of [{...record,day:'2026-11-26'},{...record,state:'OPEN'},{...record,person:'hidden'},
    {...record,checkedOutAt:null},{...record,checkedOutAt:'2026-11-26T20:00:00Z'}])
    assert.equal(staffTimeRecord.safeParse(unsafe).success,false);
});

test('receipt is minimal and only confirms the sealed action, exact date, operation and checkout record',()=>{
  const attempt:StaffTimeAttempt={school,day,timezone,action:'CHECK_OUT',operationId,entry:id};
  const receipt=staffTimeReceipt.parse({id,day,action:'CHECK_OUT',operationId,occurredAt:checkedOutAt});
  assert.equal(staffTimeReceiptMatches(attempt,receipt),true);
  for(const wrong of [{...receipt,id:other},{...receipt,operationId:other},{...receipt,action:'CHECK_IN' as const},
    {...receipt,occurredAt:'2026-11-28T10:30:00Z'}])assert.equal(staffTimeReceiptMatches(attempt,wrong),false);
  assert.equal(staffTimeReceipt.safeParse({...receipt,device:'private'}).success,false);
});

test('review stays sealed to the exact valid browser session, school, date, zone and operation',async()=>{
  const key=randomBytes(32);
  const a='a'.repeat(64),b='b'.repeat(64);
  const attempt:StaffTimeAttempt={school,day,timezone,action:'CHECK_IN',operationId,entry:null};
  const ticket=await sealOwnStaffTime(key,a,attempt);
  assert.equal(ticket.includes(operationId),false);
  assert.deepEqual(await openOwnStaffTime(key,a,ticket),attempt);
  assert.equal(await openOwnStaffTime(key,b,ticket),null);
  assert.equal(await openOwnStaffTime(randomBytes(32),a,ticket),null);
  assert.equal(await openOwnStaffTime(key,a,ticket+'tamper'),null);
});

test('elapsed span floors the exact pair without guessing the school clock or rounding across a minute',()=>{
  const interval=(start:string,end:string|null)=>staffTimeRecordedInterval({checkedInAt:start,checkedOutAt:end});
  assert.equal(interval('2026-11-01T01:30:00-04:00','2026-11-01T01:30:00-05:00'),'1 hour');
  assert.equal(interval('2026-03-08T01:45:00-05:00','2026-03-08T03:15:00-04:00'),'30 minutes');
  assert.equal(interval('2026-11-27T09:00:00.000002Z','2026-11-27T09:01:00.000001Z'),'Less than 1 minute');
  assert.equal(interval('2026-11-27T09:00:00.000002Z','2026-11-27T10:01:00.000002Z'),'1 hour 1 minute');
  assert.equal(interval('2026-11-27T09:00:00.000002Z','2026-11-27T12:35:00.000002Z'),'3 hours 35 minutes');
  assert.equal(interval('2026-11-27T09:00:00.000002Z','2026-11-27T09:00:00.000001Z'),null);
  assert.equal(interval('2026-11-27T09:00:00Z',null),null);
});

test('closed records enforce exact instant order inside one millisecond and across offsets',()=>{
  const closed=(checkedInAt:string,checkedOutAt:string,recordDay=day,zone=timezone)=>
    ({id,day:recordDay,timezone:zone,state:'CLOSED' as const,checkedInAt,checkedOutAt});
  const micros=closed('2026-11-27T09:00:00.000002Z','2026-11-27T09:00:00.000001Z');
  const nanos=closed('2026-11-27T09:00:00.000000002Z','2026-11-27T09:00:00.000000001Z');
  const reversedFold=closed('2026-11-01T01:30:00-05:00','2026-11-01T01:30:00-04:00','2026-11-01','America/New_York');
  assert.equal(staffTimeRecord.safeParse(micros).success,false);
  assert.equal(staffTimeRecord.safeParse(nanos).success,false);
  assert.equal(staffTimeRecord.safeParse(reversedFold).success,false);

  const forward={...nanos,checkedInAt:nanos.checkedOutAt,checkedOutAt:nanos.checkedInAt};
  const sameInstant=closed('2026-11-27T09:00:00.000000002Z','2026-11-27T14:30:00.000000002+05:30');
  const fold=closed('2026-11-01T01:30:00-04:00','2026-11-01T01:30:00-05:00','2026-11-01','America/New_York');
  for(const valid of [forward,sameInstant,fold])assert.deepEqual(staffTimeRecord.parse(valid),valid);
  assert.equal(staffTimeRecordedInterval(sameInstant),'Less than 1 minute');
  assert.equal(staffTimeRecordedInterval(fold),'1 hour');
});
