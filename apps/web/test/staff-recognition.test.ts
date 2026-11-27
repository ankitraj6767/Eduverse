import assert from 'node:assert/strict';
import test from 'node:test';
import {RECOGNITION_DRAFT,RECOGNITION_PUBLISH,RECOGNITION_READ,RECOGNITION_REVIEW,recognitionDraftContext,recognitionDraftInput,
  recognitionGrants,recognitionReceipt,recognitionStateInput,recognitionTransitions,sameRecognitionReview,staffRecognitionRow}
  from '../lib/staff-recognition-contracts.ts';

const id='d4bc9f77-6dd5-4651-9b98-8a9af892b2eb',academicYearId='621ce0cc-fd87-458f-bf70-066cb7cff097';
const base={id,state:'DRAFT',revision:0,kind:'SERVICE',title:'Fictional volunteer contribution',recordedOn:'2090-01-10',
  releasedOn:null,academicYearLabel:'2090',classLabel:'Fictional class',section:'A'};
const row=staffRecognitionRow.parse({...base,actor:'private'});
const allowed={canApprove:true,canDecline:false,canRelease:true,canWithdraw:false};
test('four staff capabilities are independent and action flags narrow review',()=>{
  const caps={canRead:true,canDraft:true,canReview:true,canPublish:true,titleGuidance:'Positive only',schoolToday:'2090-01-10'};
  const publisher=recognitionGrants([RECOGNITION_PUBLISH],caps);
  assert.deepEqual(publisher,{canRead:false,canDraft:false,canReview:false,canPublish:true});
  assert.deepEqual(recognitionTransitions(publisher,null,null),['RELEASED','WITHDRAWN']);
  const reads=recognitionGrants([RECOGNITION_READ,RECOGNITION_DRAFT,RECOGNITION_REVIEW],caps);
  assert.deepEqual(recognitionTransitions(reads,row,allowed),['APPROVED']);
  assert.deepEqual(recognitionTransitions(reads,row,null),[]);
});
test('draft allows positive categories, one plain line and exact supported placement only',()=>{
  assert.equal(recognitionDraftInput.safeParse({academicYearId,kind:'TEAMWORK',title:'Fictional teamwork'}).success,true);
  for(const bad of [{kind:'PENALTY',title:'Fictional'}, {kind:'ACADEMIC',title:'Line one\nLine two'}]){
    assert.equal(recognitionDraftInput.safeParse({academicYearId,...bad}).success,false);
  }
  const position={academicYearId,academicYearLabel:'2090',classLabel:'Fictional class',section:'A'};
  assert.equal(recognitionDraftContext.safeParse({placements:[position,position]}).success,false);
  const projected=recognitionDraftContext.parse({placements:[{...position,privateName:'Hidden'}],personalDetails:['Hidden']});
  assert.deepEqual(projected,{placements:[position]});
});
test('positive recognition is immutable across checked state/revision combinations and receipts remain minimal',()=>{
  assert.equal('actor' in row,false);
  assert.equal(recognitionStateInput.safeParse({state:'RELEASED',expectedRevision:1}).success,true);
  assert.equal(recognitionStateInput.safeParse({state:'RELEASED',expectedRevision:0}).success,false);
  assert.equal(recognitionStateInput.safeParse({state:'WITHDRAWN',expectedRevision:3}).success,false);
  assert.equal(staffRecognitionRow.safeParse({...base,state:'RELEASED',revision:2}).success,false);
  assert.equal(staffRecognitionRow.safeParse({...base,state:'WITHDRAWN',revision:3,releasedOn:'2090-01-10'}).success,true);
  assert.equal(sameRecognitionReview(row,{...row,title:'Different immutable title'}),false);
  assert.deepEqual(recognitionReceipt.parse({...base,state:'APPROVED',revision:1}),{id,state:'APPROVED',revision:1});
});
