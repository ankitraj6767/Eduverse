import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {canReadPlacementProvenance,placementProvenance,placementProvenancePath,placementProvenanceQuery,recordedInstantLabel} from '../lib/placement-provenance-contracts.ts';
import {openPlacementProvenance,sealPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const id=(n:number)=>'f86a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),year:id(2),cls:id(3),student:id(4)};
const roles=['placement_provenance.read','academics.manage','students.read'];
const present={schoolToday:'2026-11-27',timezone:'Asia/Kolkata',academicYearStartsOn:'2026-10-01',academicYearEndsOn:'2026-12-31',
  placementRecordedAt:'2026-09-27T13:05:02.123456+05:30',outgoingPromotionRecordedAt:'2026-11-27T08:29:01.001-03:30'};

test('all three effective grants are necessary and independent',()=>{
  assert.equal(canReadPlacementProvenance(roles),true);
  roles.forEach((_,i)=>assert.equal(canReadPlacementProvenance(roles.filter((_,idx)=>i!==idx)),false));
  assert.equal(canReadPlacementProvenance(['academics.read','students.read']),false);
});

test('strict read projection retains exact offsets, precision, dates and explicit null',()=>{
  assert.deepEqual(placementProvenance.parse(present),present);
  assert.equal(recordedInstantLabel(present.placementRecordedAt),'2026-09-27 13:05:02.123456+05:30');
  assert.equal(recordedInstantLabel(present.outgoingPromotionRecordedAt),'2026-11-27 08:29:01.001-03:30');
  assert.equal(recordedInstantLabel('2026-11-27T00:00:00Z'),'2026-11-27 00:00:00Z');
  assert.deepEqual(placementProvenance.parse({...present,outgoingPromotionRecordedAt:null}),{...present,outgoingPromotionRecordedAt:null});
  assert.equal(placementProvenance.safeParse({...present,outgoingPromotionRecordedAt:undefined}).success,false);
  for(const extra of [{student:'hidden'},{targetClass:'hidden'},{status:'ACTIVE'},{actor:'hidden'},{placementRecordedAt:'2026-11-27T00:00:00'},
    {academicYearEndsOn:'2026-09-30'}]) assert.equal(placementProvenance.safeParse({...present,...extra}).success,false);
});

test('opaque link binds current actor and exact school/year/class/learner tuple only',async()=>{
  const key=randomBytes(32);
  const ticket=await sealPlacementProvenance(key,'synthetic-a',scope);
  const path=placementProvenancePath(scope.school,ticket);
  assert.equal(path.includes(scope.student),false);
  assert.equal(path.includes(scope.cls),false);
  assert.equal(placementProvenanceQuery.safeParse({selection:ticket,student:scope.student}).success,false);
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket),scope);
  assert.equal(await openPlacementProvenance(key,'synthetic-a',id(9),ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-b',scope.school,ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket+'change'),null);
});
