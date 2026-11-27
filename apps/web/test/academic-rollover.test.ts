import assert from 'node:assert/strict';
import test from 'node:test';
import {ACADEMIC_ROLLOVER_GRANTS,academicRolloverPath,hasAcademicRolloverGrants,matchesRolloverOfferings,rolloverExactReason,
  rolloverPreview,rolloverSnapshot} from '../lib/academic-rollover-contracts.ts';

const school='d27906c9-0b71-48d8-8897-c58e33f44da5',sourceYearId='dad77867-fa0a-4bbc-b6c9-f2077fc7f2ab',
  sourceClassId='ca0d2cc9-ff21-4c74-9a00-11d12cc660a8',targetYearId='07e86f85-7d1b-450f-9cb7-7f6d3b46ae66',
  targetClassId='1f138a85-fc1c-4682-a4c7-dd3cf0fcd731';
const choice={sourceYearId,sourceClassId,targetYearId,targetClassId};
const source={yearId:sourceYearId,classId:sourceClassId,yearLabel:'2090',startsOn:'2090-01-01',endsOn:'2090-12-31',classLabel:'Fictional Class 1',section:'A'};
const target={...source,yearId:targetYearId,classId:targetClassId,yearLabel:'2091',startsOn:'2091-01-01',endsOn:'2091-12-31',classLabel:'Fictional Class 2'};
const snapshot='0'.repeat(64);
const summary={source,target,schoolToday:'2090-06-01',policy:'manual-next-year-v1',targetIsNextYear:true,snapshot,
  counts:{total:9,readyNewPlacement:2,readyExistingTargetPlacement:1,alreadyPromoted:5,otherPromotion:1,targetClassConflict:0,targetNotNextYear:0}};
test('eligibility requires all three independent grants and no additional academic reader grant',()=>{
  assert.equal(hasAcademicRolloverGrants(ACADEMIC_ROLLOVER_GRANTS),true);
  for(const missing of ACADEMIC_ROLLOVER_GRANTS)assert.equal(hasAcademicRolloverGrants(ACADEMIC_ROLLOVER_GRANTS.filter(grant=>grant!==missing)),false);
  assert.equal(hasAcademicRolloverGrants(['academics.read','academics.manage','students.read']),false);
});
test('aggregate projections conserve the exact cohort and drop incidental learner data',()=>{
  const parsed=rolloverPreview.parse({...summary,roster:['private'],source:{...source,learners:['private']}});
  assert.equal('roster' in parsed,false);
  assert.equal('learners' in parsed.source,false);
  assert.equal(matchesRolloverOfferings({school,...choice},parsed),true);
  assert.equal(matchesRolloverOfferings({school,...choice,targetClassId:sourceClassId},parsed),false);
  assert.equal(rolloverPreview.safeParse({...summary,counts:{...summary.counts,total:10}}).success,false);
  assert.equal(rolloverPreview.safeParse({...summary,counts:{...summary.counts,total:1001,readyNewPlacement:994}}).success,false);
  assert.equal(rolloverPreview.safeParse({...summary,targetIsNextYear:false}).success,false);
  assert.equal(rolloverPreview.safeParse({...summary,targetIsNextYear:false,
    counts:{total:9,readyNewPlacement:0,readyExistingTargetPlacement:0,alreadyPromoted:5,otherPromotion:1,targetClassConflict:0,targetNotNextYear:3}}).success,true);
});
test('per-learner reason and opaque freshness do not enter browser URL or return private IDs',()=>{
  const exact=rolloverExactReason.parse({reason:'ALREADY_PROMOTED',canUseManualPromotion:true,snapshot,studentId:sourceClassId,studentName:'private'});
  assert.equal('studentId' in exact,false);
  assert.equal('studentName' in exact,false);
  assert.equal(rolloverExactReason.safeParse({...exact,reason:'TARGET_CLASS_CONFLICT'}).success,false);
  assert.equal(rolloverSnapshot.safeParse('F'.repeat(64)).success,false);
  const link=academicRolloverPath(school,{...choice} as typeof choice);
  assert.equal(link.includes(snapshot),false);
  assert.equal(link.includes('student'),false);
});
