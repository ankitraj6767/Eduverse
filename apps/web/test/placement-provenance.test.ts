import assert from 'node:assert/strict';
import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT} from 'jose';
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

test('case navigation stays opaque and bound to the same provenance school, actor and expiry',async()=>{
  const key=randomBytes(32),token='synthetic-admission-provenance';
  const admissionReturn={caseId:id(12),caseListAfter:id(13)};
  const ticket=await sealPlacementProvenance(key,token,scope,admissionReturn);
  assert.ok(ticket.length<1800);
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(admissionReturn.caseId));
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(admissionReturn.caseListAfter));
  assert.deepEqual(await openPlacementProvenance(key,token,scope.school,ticket),{...scope,admissionReturn});
  assert.equal(await openPlacementProvenance(key,token,id(14),ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-other-actor',scope.school,ticket),null);
  assert.equal(placementProvenanceQuery.safeParse({selection:ticket,admissionReturn}).success,false);
  const now=Math.floor(Date.now()/1000),actor=createHash('sha256').update(token).digest('hex');
  const old=await new EncryptJWT({actor,scope,admissionReturn}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience('eduverse-placement-provenance-v1')
    .setIssuedAt(now-600).setExpirationTime(now+60).encrypt(key);
  assert.equal(await openPlacementProvenance(key,token,scope.school,old),null);
});

test('roster continuation is optional, bounded and opaque alongside an existing case Back',async()=>{
  const key=randomBytes(32),rosterAfter='S-STUDENT.040',admissionReturn={caseId:id(12),caseListAfter:id(13)};
  const ticket=await sealPlacementProvenance(key,'synthetic-a',scope,admissionReturn,rosterAfter);
  assert.ok(ticket.length<=1800);
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(rosterAfter));
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket),{...scope,admissionReturn,rosterAfter});
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,
    await sealPlacementProvenance(key,'synthetic-a',scope)),scope);
  for(const cursor of ['','a'.repeat(41),'a&studentAfter=b']){
    await assert.rejects(sealPlacementProvenance(key,'synthetic-a',scope,undefined,cursor));
  }
});
