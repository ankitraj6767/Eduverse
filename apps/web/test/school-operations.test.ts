import assert from 'node:assert/strict';
import {test} from 'node:test';
import {minusOperationsDays,operationsCapability,operationsOverview,operationsPath,operationsQuery,schoolOperationsCards}
  from '../lib/school-operations-contracts.ts';

const school='a39fbe8c-91ed-4e0b-9b86-82cbe511bf72';
const result={schoolToday:'2026-11-28',earliestAttendanceDay:'2026-10-29',attendanceDay:'2026-11-27',timezone:'Asia/Kolkata',
  learners:null,attendance:{marked:0,present:0,late:0,absent:0,excused:0},admissions:{cases:3},libraryInventory:null,
  circulation:null,transport:null,hostel:null};
test('only validated ISO days within server school-local window can be shown',()=>{
  assert.equal(minusOperationsDays('2024-03-01',30),'2024-01-31');
  assert.equal(operationsPath(school,'2024-02-29'),'/workspace/'+school+'/operations?day=2024-02-29');
  assert(!operationsQuery.safeParse({day:'2025-02-29'}).success);
  assert(!operationsQuery.safeParse({day:['2026-11-28','2026-11-27']}).success);
  assert(operationsOverview.safeParse(result).success);
  assert(!operationsOverview.safeParse({...result,earliestAttendanceDay:'2026-10-28'}).success);
  assert(!operationsOverview.safeParse({...result,attendanceDay:'2026-11-29'}).success);
  assert(!operationsOverview.safeParse({...result,timezone:'Browser Guess'}).success);
});
test('redacted sections are omitted; legitimate zero count remains distinct',()=>{
  const parsed=operationsOverview.parse(result),cards=schoolOperationsCards(parsed);
  assert.deepEqual(cards.map(({id})=>id),['attendance','admissions']);
  assert.deepEqual(cards[0].metrics.map(({count})=>count),[0,0,0,0,0]);
  const sparse=operationsOverview.parse({...result,admissions:null,attendance:null});
  assert.deepEqual(schoolOperationsCards(sparse),[]);
});
test('aggregate contract fails closed on malformed or privacy-expanding sections',()=>{
  const window={schoolToday:result.schoolToday,earliestAttendanceDay:result.earliestAttendanceDay,timezone:result.timezone};
  assert(operationsCapability.safeParse({enabled:true,...window}).success);
  assert(!operationsCapability.safeParse({enabled:false,...window}).success);
  assert(!operationsOverview.safeParse({...result,attendance:{...result.attendance,marked:1}}).success);
  assert(!operationsOverview.safeParse({...result,admissions:{...result.admissions,caseNames:['fictional excluded record']}}).success);
  assert(!operationsOverview.safeParse({...result,admissions:{cases:-1}}).success);
  assert(!operationsOverview.safeParse({...result,circulation:{openLoans:2,overdueToday:3}}).success);
});
