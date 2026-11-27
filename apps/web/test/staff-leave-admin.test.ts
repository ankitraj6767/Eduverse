import assert from 'node:assert/strict';
import {test} from 'node:test';
import {LEAVE_CONFIGURE,LEAVE_REQUEST,LEAVE_REVIEW,canDecideStaffLeave,createStaffLeaveCategory,editStaffLeaveCategory,
  leaveAdminCapability,leaveAdminDecision,leaveAdminGrants,leaveAdminPageQuery,sameStaffLeaveSnapshot,staffLeaveAdminPath,staffLeaveReviewItem}
  from '../lib/staff-leave-admin-contracts.ts';
const school='b4c7274b-5dea-4239-a878-d646570955dd',id='11286635-08ba-45f0-8b7f-3c69369ec6c1',categoryId='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f';
test('review/configuration stay independent of each other and self-request',()=>{
  const caps=leaveAdminCapability.parse({canRequest:true,canReview:true,canConfigure:true,schoolToday:'2026-11-27'});
  assert.deepEqual(leaveAdminGrants(caps,[LEAVE_REQUEST]),{canReview:false,canConfigure:false});
  assert.deepEqual(leaveAdminGrants(caps,[LEAVE_REVIEW]),{canReview:true,canConfigure:false});
  assert.deepEqual(leaveAdminGrants(caps,[LEAVE_CONFIGURE]),{canReview:false,canConfigure:true});
  assert(!leaveAdminCapability.safeParse({...caps,schoolToday:'2025-02-29'}).success);
});
test('exact reviewer sees labels and dates but never raw actors or reasons',()=>{
  const row=staffLeaveReviewItem.parse({id,categoryId,categoryLabel:'Fictional category',staffLabel:'Fictional staff',
    startsOn:'2026-12-02',endsOn:'2026-12-05',state:'PENDING',revision:0});
  assert(canDecideStaffLeave(row));
  assert(!canDecideStaffLeave({...row,state:'APPROVED'}));
  assert(!canDecideStaffLeave({...row,revision:Number.MAX_SAFE_INTEGER}));
  assert(!staffLeaveReviewItem.safeParse({...row,startsOn:'2026-12-06'}).success);
  assert(!staffLeaveReviewItem.safeParse({...row,staffSubject:'hidden-synthetic-actor'}).success);
  assert(!staffLeaveReviewItem.safeParse({...row,reason:'excluded plain text'}).success);
  assert(sameStaffLeaveSnapshot(row,{...row,state:'APPROVED',revision:1}));
  assert(!sameStaffLeaveSnapshot(row,{...row,endsOn:'2026-12-07'}));
  assert(!leaveAdminDecision.safeParse('APPROVED').success);
});
test('category writes validate canonical code and strict revision; exact route is unpaged',()=>{
  assert.deepEqual(createStaffLeaveCategory.parse({code:' personal-1 ',label:' Example category '}),{code:'PERSONAL-1',label:'Example category'});
  assert(!createStaffLeaveCategory.safeParse({code:'foo/bar',label:'Name'}).success);
  assert.deepEqual(editStaffLeaveCategory.parse({label:'Example category',enabled:'disabled',expectedRevision:'0'}),
    {label:'Example category',enabled:false,expectedRevision:0});
  assert(!editStaffLeaveCategory.safeParse({label:'Example category',enabled:'enabled',expectedRevision:'0.0'}).success);
  assert(!leaveAdminPageQuery.safeParse({after:[id,categoryId]}).success);
  assert.equal(staffLeaveAdminPath(school,'review',id),'/workspace/'+school+'/staff-leave/review/'+id);
  assert.throws(()=>staffLeaveAdminPath(school,'review',id,categoryId));
});
