import assert from 'node:assert/strict';
import test from 'node:test';
import {canWithdrawObjectivePointerOnly,matchesObjectiveWithdrawalPointer,OBJECTIVES_BASE,OBJECTIVES_DRAFT,OBJECTIVES_PUBLISH,OBJECTIVES_READ,hasObjectiveAccess,objectiveContext,objectiveDraft,objectiveDraftUpdate,
  objectiveGrants,objectivePointerUpdate,objectiveWorkspacePath,sameObjectiveContext,sameObjectiveDraft} from '../lib/curriculum-objective-contracts.ts';

const schoolId='f741cc80-cf39-4fbb-a5d5-fd90df2c6500',yearId='f49f67e7-b314-4f7f-9347-8797a95d4b7a',
  classId='77142b64-3ebf-4202-a417-fc4c5e00d9fa',termId='41663625-d43c-4505-88dd-7e70bfc70a21',
  subjectId='84a7c6f6-6774-41eb-a33f-0de9c92e1d21',snapshotId='e036b35f-b070-44ef-974c-ff774849110c';
const objectives=['Compare two fictional examples.','Explain the choices in order.'];
test('objective permissions require academics.read as well as separate effective access',()=>{
  const caps={canRead:true,canDraft:true,canPublish:true};
  assert.equal(hasObjectiveAccess([OBJECTIVES_DRAFT]),false);
  assert.deepEqual(objectiveGrants([OBJECTIVES_BASE,OBJECTIVES_READ],caps),{canRead:true,canDraft:false,canPublish:false});
  assert.deepEqual(objectiveGrants([OBJECTIVES_BASE,OBJECTIVES_PUBLISH],caps),{canRead:false,canDraft:false,canPublish:true});
  assert.deepEqual(objectiveGrants([OBJECTIVES_BASE,OBJECTIVES_DRAFT],{...caps,canDraft:false}),{canRead:false,canDraft:false,canPublish:false});
});
test('ordered bounded plain objectives do not accept markup, addresses, controls or hidden fields',()=>{
  assert.deepEqual(objectiveDraftUpdate.parse({expectedRevision:0,objectives:[' '+objectives[0]+' ',objectives[1]]}),
    {expectedRevision:0,objectives});
  for(const text of ['<b>unsafe markup</b>','https://example.test','//example.test','example.test','name@example.test','A\nB','A'.repeat(241)]){
    assert.equal(objectiveDraftUpdate.safeParse({expectedRevision:0,objectives:[text]}).success,false);
  }
  assert.equal(objectiveDraftUpdate.safeParse({expectedRevision:0,objectives:['Café', 'Cafe\u0301']}).success,false);
  assert.equal(objectiveDraftUpdate.safeParse({expectedRevision:0,objectives:['Compare when x < 3 and y > 4.']}).success,true);
  assert.equal(objectiveDraftUpdate.safeParse({expectedRevision:0,objectives:[]}).success,false);
  assert.equal(objectiveDraftUpdate.safeParse({expectedRevision:0,objectives:Array(13).fill('Fictional goal')}).success,false);
});
test('review must preserve whole exact tuple, labels, current revision and snapshot order',()=>{
  const context=objectiveContext.parse({academicYearLabel:'2090',termLabel:'Fictional term',classLabel:'Fictional class',section:'A',
    subjectCode:'MATH',subjectLabel:'Fictional math',studentName:'private'});
  assert.equal('studentName' in context,false);
  assert.equal(sameObjectiveContext(context,{...context,termLabel:'Fictional renamed term'}),false);
  const draft=objectiveDraft.parse({snapshotId,objectives,revision:1,publishedId:null,canPublish:true,canWithdraw:false});
  assert.equal(sameObjectiveDraft(draft,{...draft,objectives:[...objectives].reverse()}),false);
  assert.equal(sameObjectiveDraft(draft,{...draft,revision:2}),false);
  assert.equal(objectivePointerUpdate.safeParse({snapshotId,expectedRevision:0}).success,false);
  assert.equal(objectiveDraft.safeParse({...draft,publishedId:snapshotId,canPublish:true}).success,false);
  assert.match(objectiveWorkspacePath(schoolId,{yearId,classId,termId,subjectId}),new RegExp(termId+'/'+classId+'/'+subjectId+'$'));
});
test('publisher-only metadata withdrawal matches exactly the divergent current publication and revision',()=>{
  const grants={canRead:false,canPublish:true};
  const publishedId='991b4f33-91e5-4419-860a-e5f6bed6bedc';
  const draft=objectiveDraft.parse({snapshotId,objectives,revision:3,publishedId,canPublish:true,canWithdraw:true});
  const review={snapshotId:publishedId,expectedRevision:3};
  assert.equal(canWithdrawObjectivePointerOnly(grants,draft),true);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,draft,review),true);
  assert.equal(matchesObjectiveWithdrawalPointer({...grants,canRead:true},draft,review),false);
  assert.equal(matchesObjectiveWithdrawalPointer({...grants,canPublish:false},draft,review),false);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,{...draft,canWithdraw:false},review),false);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,{...draft,publishedId:snapshotId},review),false);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,{...draft,publishedId:null},review),false);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,draft,{...review,snapshotId}),false);
  assert.equal(matchesObjectiveWithdrawalPointer(grants,draft,{...review,expectedRevision:4}),false);
});
