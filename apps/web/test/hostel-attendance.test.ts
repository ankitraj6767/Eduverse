import assert from 'node:assert/strict';
import {test} from 'node:test';
import {HOSTEL_ATTENDANCE_MANAGE,HOSTEL_ATTENDANCE_READ,allowedRollCallDay,exactUnmarkedBed,hostelAttendanceMark,hostelAttendanceReceipt,
  hostelMarkInstruction,hostelRollCallBed,rollCallCapability,rollCallGrants,roomRollCallPath,roomRollCallQuery} from '../lib/hostel-attendance-contracts.ts';
const id='b4c7274b-5dea-4239-a878-d646570955dd',building='11286635-08ba-45f0-8b7f-3c69369ec6c1',room='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f';
const row={allocationId:id,bedCode:'BED-1',status:'UNMARKED' as const};
const caps=rollCallCapability.parse({canRead:true,canManage:true,schoolToday:'2026-11-27',earliestDay:'2026-10-28',timezone:'Asia/Kolkata'});
test('independent roll call permissions and school-local 31-day history window',()=>{
  assert.deepEqual(rollCallGrants([HOSTEL_ATTENDANCE_MANAGE],caps),{canRead:false,canManage:true});
  assert.deepEqual(rollCallGrants([HOSTEL_ATTENDANCE_READ],caps),{canRead:true,canManage:false});
  assert(allowedRollCallDay('2026-10-28',caps));
  assert(allowedRollCallDay('2026-11-27',caps));
  assert(!allowedRollCallDay('2026-10-27',caps));
  assert(!allowedRollCallDay('2026-11-28',caps));
  assert(!rollCallCapability.safeParse({...caps,earliestDay:'2026-10-27'}).success);
  assert(!roomRollCallQuery.safeParse({day:'2026-11-27'}).success);
  assert.equal(roomRollCallPath({school:id,building,room},{mode:'history',day:'2026-11-27'}),
    '/workspace/'+id+'/hostel-attendance/'+building+'/'+room+'?mode=history&day=2026-11-27');
});
test('exact current mark target never follows an allocation transfer or infers past status',()=>{
  assert(exactUnmarkedBed([row],row));
  assert(!exactUnmarkedBed([row],{...row,bedCode:'BED-2'}));
  assert(!exactUnmarkedBed([{...row,status:'MARKED_ELSEWHERE'}],row));
  assert(!hostelRollCallBed.safeParse({...row,status:'MARKED_ELSEWHERE',previousRoom:'hidden'}).success);
  assert(!hostelRollCallBed.safeParse({...row,studentName:'hidden synthetic learner'}).success);
  assert(!hostelAttendanceReceipt.safeParse({id,attendanceDay:'2026-11-27',status:'PRESENT'}).success);
  assert(!hostelAttendanceMark.safeParse({id,allocationId:id,bedCode:'BED-1',attendanceDay:'2026-11-27',
    recordedAt:'2026-11-27T11:00:00Z',status:'MARKED_ELSEWHERE'}).success);
});
test('reviewed write binds status, operation and exact school day without guessing fields',()=>{
  const timed={status:'PRESENT',operationId:id,expectedDay:'2026-11-27'};
  assert.deepEqual(hostelMarkInstruction.parse(timed),timed);
  assert(!hostelMarkInstruction.safeParse({status:'PRESENT',operationId:id}).success);
  assert(!hostelMarkInstruction.safeParse({...timed,status:'UNMARKED'}).success);
  assert(!hostelMarkInstruction.safeParse({...timed,bedCode:'BED-1'}).success);
});
