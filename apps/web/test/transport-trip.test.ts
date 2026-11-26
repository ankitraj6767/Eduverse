import assert from 'node:assert/strict';
import {test} from 'node:test';
import {markTripInput,permittedTripActions,staffTripPath,transitionTripInput,tripCapability,tripDetailQuery,tripListQuery,
  tripPlanningDay,tripRider,validTripMarks,validTripWindow,type TripRecord,type TripRoute} from '../lib/transport-trip-contracts.ts';
const id='836fe27e-a88d-4222-9ecf-fa8e8f5a450d',other='67535cbf-1883-4b7d-b298-0a4a7286624b';
const trip:TripRecord={id,serviceOn:'2026-11-26',direction:'PICKUP',state:'READY',revision:0};
const route:TripRoute={id:other,code:'BUS-A',label:'Fictional route',state:'PUBLISHED'};
test('school-local planning and paging date bounds are inclusive and strictly parsed',()=>{
  assert(validTripWindow('2026-11-26','2026-12-27'));
  assert(!validTripWindow('2026-11-26','2026-12-28'));
  assert(!validTripWindow('2026-11-26','2026-11-25'));
  assert(tripPlanningDay('2024-05-29','2024-02-29'));
  assert(!tripPlanningDay('2024-05-30','2024-02-29'));
  assert(!tripPlanningDay('2024-02-28','2024-02-29'));
  assert.equal(tripListQuery.safeParse({from:'2026-11-26'}).success,false);
  assert.equal(tripDetailQuery.safeParse({after:id}).success,false);
  assert.equal(staffTripPath(id,other,id,{riderAfter:other}),'/workspace/'+id+'/transport-trips/'+other+'/'+id+'?riderAfter='+other);
});
test('scoped operator can start same-day and end, but cannot cancel or start archived plans',()=>{
  assert.deepEqual(permittedTripActions(trip,route,false,'2026-11-26'),['STARTED']);
  assert.deepEqual(permittedTripActions(trip,route,false,'2026-11-27'),[]);
  assert.deepEqual(permittedTripActions(trip,{...route,state:'ARCHIVED'},true,'2026-11-26'),['CANCELLED']);
  assert.deepEqual(permittedTripActions({...trip,state:'STARTED'},route,false,'2026-11-26'),['ENDED']);
  assert.deepEqual(permittedTripActions({...trip,state:'ENDED'},route,true,'2026-11-26'),[]);
  assert.equal(tripCapability.safeParse({canRead:false,canPlan:true,schoolToday:trip.serviceOn,timezone:'UTC'}).success,false);
});
test('only direction-compatible frozen rider marks are permitted on started trips',()=>{
  assert.deepEqual(validTripMarks(trip),[]);
  assert.deepEqual(validTripMarks({...trip,state:'STARTED'}),['BOARDED','ABSENT']);
  assert.deepEqual(validTripMarks({...trip,state:'STARTED',direction:'DROP_OFF'}),['DROPPED_OFF','ABSENT']);
  assert.equal(markTripInput.safeParse({mark:'UNMARKED',expectedRevision:'0'}).success,false);
  assert.equal(markTripInput.safeParse({mark:'ABSENT',expectedRevision:'01'}).success,false);
  assert.equal(transitionTripInput.safeParse({state:'READY',expectedRevision:'0'}).success,false);
});
test('frozen rider response strips information unrelated to the exact operation',()=>{
  const rider={studentId:id,studentName:'Synthetic rider',stopLabel:'Synthetic stop',mark:'UNMARKED',revision:0};
  assert.deepEqual(tripRider.parse({...rider,gps:'drop',studentNumber:'drop',parentContact:'drop'}),rider);
});
