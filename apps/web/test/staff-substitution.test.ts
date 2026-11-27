import assert from 'node:assert/strict';
import test from 'node:test';
import {SUBSTITUTIONS_COVER,SUBSTITUTIONS_DRAFT,SUBSTITUTIONS_PUBLISH,SUBSTITUTIONS_READ,teacherSubstitutionGrants}
  from '../lib/teacher-substitution-capability-contracts.ts';
import {canUseSubstitutionTarget,latestSubstitutionDay,sameSubstitutionContext,sameSubstitutionRecord,staffSubstitutionPath,substitutionContext,
  substitutionLocation,substitutionReceipt,substitutionRecord,substitutionTransition} from '../lib/staff-substitution-contracts.ts';

const school='07de2964-dec4-4fdb-aac0-35ba8990de75',period='4e534e9a-13f7-4258-94cc-8d0c85fe56b5',
  cls='2ef7865d-8a2b-4be3-ac0d-eae1d84bb22b',term='7dd0ff1e-c170-4735-adfa-59483ba92974',
  year='9ecaf3ea-a469-450a-90f0-94081b67153d',candidateId='17ee09e9-5af7-477b-8ea3-e939cc2bcc49';
const date='2090-02-02',timezone='Asia/Kolkata';
const scope={school,year,cls,term,period,date};
const ctx=substitutionContext.parse({coverOn:date,startsAt:'12:00',endsAt:'13:00',timezone,classLabel:'Fictional class',
  subjectLabel:'Fictional algebra',canDraftHere:true,teacher:'private',leaveReason:'private'});
const row=substitutionRecord.parse({id:period,candidateId,candidateLabel:'Coverage teacher Fictional',coverOn:date,
  timezone,state:'DRAFT',revision:0,authorSubject:'private'});
test('read, draft, publish and own coverage are independent and transitions require current action authority',()=>{
  const flags={canRead:true,canDraft:true,canPublish:true,canCover:true,schoolToday:'2090-01-15',timezone};
  const author=teacherSubstitutionGrants([SUBSTITUTIONS_READ,SUBSTITUTIONS_DRAFT],flags);
  const publisher=teacherSubstitutionGrants([SUBSTITUTIONS_READ,SUBSTITUTIONS_PUBLISH],flags);
  assert.deepEqual(teacherSubstitutionGrants([SUBSTITUTIONS_COVER],flags),{canRead:false,canDraft:false,canPublish:false,canCover:true});
  assert.equal(canUseSubstitutionTarget(author,row,'ASSIGNED',{canAssign:true,canCancel:true}),false);
  assert.equal(canUseSubstitutionTarget(author,row,'CANCELLED',{canAssign:false,canCancel:true}),true);
  assert.equal(canUseSubstitutionTarget(publisher,row,'ASSIGNED',{canAssign:false,canCancel:true}),false);
  assert.equal(canUseSubstitutionTarget(publisher,{...row,state:'ASSIGNED',revision:1},'CANCELLED',{canAssign:false,canCancel:true}),true);
});
test('a substitution uses one exact dated manual scope and verified private occurrence labels only',()=>{
  assert.equal(substitutionLocation.safeParse({...scope,date:'2090-02-30'}).success,false);
  assert.equal(substitutionLocation.safeParse({...scope,period:'../period'}).success,false);
  assert.equal(staffSubstitutionPath(school,scope,period).endsWith('date=2090-02-02'),true);
  assert.throws(()=>staffSubstitutionPath(school,{year,cls,term,period},period));
  assert.equal(latestSubstitutionDay('2090-01-15'),'2090-02-14');
  assert.equal(latestSubstitutionDay('9999-12-31'),'9999-12-31');
  assert.equal('teacher' in ctx,false);
  assert.equal('leaveReason' in ctx,false);
  assert.equal(sameSubstitutionContext(ctx,{...ctx,timezone:'Europe/London'}),false);
});
test('CAS validates current state, scope dates and reviewed candidate without exposing internal staff identity',()=>{
  assert.equal('authorSubject' in row,false);
  assert.equal(substitutionTransition.safeParse({state:'ASSIGNED',expectedRevision:1}).success,false);
  assert.equal(substitutionTransition.safeParse({state:'CANCELLED',expectedRevision:2}).success,false);
  assert.equal(substitutionReceipt.safeParse({...row,state:'CANCELLED',revision:1}).success,true);
  assert.equal(substitutionReceipt.safeParse({...row,state:'CANCELLED',revision:2}).success,true);
  assert.equal(sameSubstitutionRecord(row,{...row,candidateLabel:'Changed'}),false);
  assert.equal(sameSubstitutionRecord(row,{...row,coverOn:'2090-02-03'}),false);
});
