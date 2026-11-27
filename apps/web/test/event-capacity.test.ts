import assert from 'node:assert/strict';
import test from 'node:test';
import {capacityIsUnchanged,capacityIssue,capacityReviewMatches,EVENT_CAPACITY_MANAGE,EVENT_CAPACITY_READ,eventCapacityFieldInput,
  eventCapacityGrants,eventCapacityInput,eventCapacityPath,eventCapacityView} from '../lib/event-capacity-contracts.ts';

const today='2030-01-05';
const flags={canReadCapacity:true,canManageCapacity:true,canRegisterSelf:false,canReadLinkedChildren:false,schoolToday:today};
const base={capacity:8,opensOn:today,closesOn:'2030-01-31',enabled:true,expectedRevision:2};
const review=eventCapacityView.parse({...base,reserved:3,revision:2,schoolToday:today});
test('capacity grants intersect live flags and local permissions independently',()=>{
  assert.deepEqual(eventCapacityGrants([EVENT_CAPACITY_MANAGE],flags),{canRead:false,canManage:true});
  assert.deepEqual(eventCapacityGrants([EVENT_CAPACITY_READ],{...flags,canReadCapacity:false}),{canRead:false,canManage:false});
  assert.deepEqual(eventCapacityGrants(['calendar.manage'],flags),{canRead:false,canManage:false});
  assert.throws(()=>eventCapacityPath('c0e6c828-30d9-4ec5-9c2f-dabd1ebf9220','../events'));
});
test('dates are inclusive up to 90 days and must close before the event',()=>{
  assert.equal(eventCapacityInput.safeParse({...base,opensOn:'2030-01-01',closesOn:'2030-03-31'}).success,true);
  for(const patch of [{opensOn:'2030-01-01',closesOn:'2030-04-01'},{opensOn:'2030-02-30'},{capacity:1001},{expectedRevision:Number.MAX_SAFE_INTEGER}]){
    assert.equal(eventCapacityInput.safeParse({...base,...patch}).success,false);
  }
  assert.equal(eventCapacityFieldInput.safeParse({...base,capacity:'2e1',expectedRevision:'2',enabled:'enabled'}).success,false);
  assert.match(capacityIssue(base,'2030-01-31',today)??'',/close before/);
  assert.match(capacityIssue(base,'2030-02-01','2030-02-01')??'',/event has started/);
  assert.match(capacityIssue(base,'2030-03-01','2030-02-01')??'',/Enabled window/i);
  assert.equal(capacityIssue({...base,enabled:false},'2030-03-01','2030-02-01'),undefined);
  assert.match(capacityIssue(base,'2030-03-01',today,9)??'',/occupied seat total/);
});
test('projection keeps seat data out; configuration comparisons use authoritative fields',()=>{
  assert.equal(eventCapacityView.safeParse({...review,reserved:9}).success,false);
  assert.equal(eventCapacityView.safeParse({...review,capacity:null,enabled:false,opensOn:null,closesOn:null,revision:0,reserved:0}).success,true);
  assert.equal(eventCapacityView.safeParse({...review,reserved:2,attendees:['private']}).data?.reserved,2);
  assert.equal('attendees' in eventCapacityView.parse({...review,attendees:['private']}),false);
  assert.equal(capacityIsUnchanged(review,base),true);
  assert.equal(capacityReviewMatches(review,{...review,revision:3}),false);
  // Occupancy may fluctuate without a configuration change; backend still validates the capacity floor under lock.
  assert.equal(capacityReviewMatches(review,{...review,reserved:5}),true);
});
