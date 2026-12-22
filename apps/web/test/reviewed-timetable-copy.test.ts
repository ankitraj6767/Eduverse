import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {canCopyTimetable,copyQuery,copyScope,copyApiPath,copyReview,exactCopyReview,
  exactCopyReceipt,recordedId,sameCopyBasis,runReviewedCopy,type CopyReview,type ReviewEnvelope} from '../lib/reviewed-timetable-copy-contracts.ts';
import {sealCopyReview,openCopyReview} from '../lib/reviewed-timetable-copy-ticket.ts';

const uuid=(n:number)=>'a131f001-0000-4000-8000-'+n.toString(16).padStart(12,'0');
const scope=copyScope.parse({school:uuid(1),year:uuid(2),cls:uuid(3),source:uuid(4),target:uuid(5)});
const row={id:uuid(6),subjectId:uuid(7),subjectCode:'MATH',subjectLabel:'Mathematics',weekday:1,startsAt:'09:00',endsAt:'10:00',room:null};
const review=copyReview.parse({source:{id:scope.source,label:'Term one',startsOn:'2026-01-01',endsOn:'2026-03-31'},
  target:{id:scope.target,label:'Term two',startsOn:'2027-01-01',endsOn:'2027-03-31'},sourcePeriods:[row],fingerprint:'a'.repeat(64),
  alreadyRecorded:false,targetContainsOtherPeriods:false});
const envelope:ReviewEnvelope={scope,review};
const recorded=(other=false):CopyReview=>({...review,alreadyRecorded:true,targetContainsOtherPeriods:other});
const receipt=(other=false)=>({sourceTermId:scope.source,targetTermId:scope.target,
  recordedPeriods:[{...row,id:recordedId(review.fingerprint,row.id)}],targetContainsOtherPeriods:other});
const manager=async()=>true;
function harness(before:CopyReview,after:CopyReview|Error,send:()=>Promise<{status:number;body:unknown}>){
  let reads=0,writes=0;
  return {run:()=>runReviewedCopy(envelope,async()=>{reads++;if(reads===1)return before;if(after instanceof Error)throw after;return after;},
    async()=>{writes++;return send();},manager),counts:()=>({reads,writes})};
}
test('requires exact distinct canonical scope and both manager grants',()=>{
  assert.equal(canCopyTimetable(['academics.read']),false);
  assert.equal(canCopyTimetable(['academics.manage']),false);
  assert.equal(canCopyTimetable(['academics.read','academics.manage']),true);
  assert.equal(copyQuery.safeParse({year:scope.year,class:scope.cls,source:scope.source}).success,false);
  assert.equal(copyQuery.safeParse({year:scope.year,class:scope.cls,source:[scope.source],target:scope.target}).success,false);
  assert.equal(copyQuery.safeParse({year:scope.year,class:scope.cls,source:scope.target,target:scope.target}).success,false);
  assert.equal(copyScope.safeParse({...scope,school:scope.school.toUpperCase()}).success,false);
  assert.match(copyApiPath(scope),new RegExp('/terms/'+scope.target+'/timetable-copy$'));
});
test('strict source review rejects hidden teacher, wrong scope, duplicate or unordered periods and unknown flags',()=>{
  assert.throws(()=>exactCopyReview({...review,sourcePeriods:[{...row,teacherSubject:'private'}]},scope));
  assert.throws(()=>exactCopyReview({...review,source:{...review.source,id:uuid(12)}},scope));
  assert.throws(()=>exactCopyReview({...review,sourcePeriods:[row,row]},scope));
  assert.throws(()=>exactCopyReview({...review,sourcePeriods:[{...row,id:uuid(9),weekday:2},row]},scope));
  assert.throws(()=>exactCopyReview({...review,targetContainsOtherPeriods:true},scope));
  assert.throws(()=>exactCopyReview({...review,sourcePeriods:[{...row,startsAt:'29:00'}]},scope));
  assert.throws(()=>exactCopyReview({...review,sourcePeriods:Array.from({length:51},(_,i)=>({...row,id:uuid(10+i)}))},scope));
});
test('receipt accepts exact deterministic IDs, narrow wire, exact statuses; 201 cannot include other rows',()=>{
  const value=receipt();
  assert.match(value.recordedPeriods[0].id,/^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.deepEqual(exactCopyReceipt(value,201,scope,review),value);
  assert.deepEqual(exactCopyReceipt(receipt(true),200,scope,review),receipt(true));
  assert.throws(()=>exactCopyReceipt(receipt(true),201,scope,review));
  assert.throws(()=>exactCopyReceipt(value,202,scope,review));
  assert.throws(()=>exactCopyReceipt({...value,recordedPeriods:[row]},201,scope,review));
  assert.throws(()=>exactCopyReceipt({...value,targetTermId:uuid(20)},200,scope,review));
  assert.throws(()=>exactCopyReceipt({...value,recordedPeriods:[{...value.recordedPeriods[0],subjectLabel:'Other'}]},200,scope,review));
});
test('only strict receipt plus separate exact current readback is positive',async()=>{
  const h=harness(review,recorded(),async()=>({status:201,body:receipt()}));
  assert.deepEqual(await h.run(),{kind:'verified',count:1,otherPeriods:false});assert.deepEqual(h.counts(),{reads:2,writes:1});
});
test('200 historical race distinguishes additional target periods using current readback',async()=>{
  const h=harness(review,recorded(true),async()=>({status:200,body:receipt(true)}));
  assert.deepEqual(await h.run(),{kind:'verified',count:1,otherPeriods:true});assert.equal(h.counts().writes,1);
});
test('already recorded exact review never POSTs',async()=>{
  const h=harness(recorded(),recorded(true),async()=>{throw Error('never called');});
  assert.deepEqual(await h.run(),{kind:'verified',count:1,otherPeriods:true});assert.deepEqual(h.counts(),{reads:2,writes:0});
});
test('stale review prevents POST and new source after response is not exact proof',async()=>{
  const changed={...review,fingerprint:'b'.repeat(64)};
  const h=harness(changed,recorded(),async()=>({status:201,body:receipt()}));
  assert.deepEqual(await h.run(),{kind:'stale'});assert.equal(h.counts().writes,0);
  const second=harness(review,{...recorded(),sourcePeriods:[{...row,id:uuid(20)}]},async()=>({status:201,body:receipt()}));
  assert.deepEqual(await second.run(),{kind:'uncertain'});assert.equal(second.counts().writes,1);
  assert.equal(sameCopyBasis(review,changed),false);
});
test('lost response uses one independent readback, never retries',async()=>{
  const h=harness(review,recorded(),async()=>{throw Error('response lost');});
  assert.deepEqual(await h.run(),{kind:'verified',count:1,otherPeriods:false});assert.deepEqual(h.counts(),{reads:2,writes:1});
  const lost=harness(review,new Error('readback unavailable'),async()=>{throw Error('response lost');});
  assert.deepEqual(await lost.run(),{kind:'uncertain'});assert.deepEqual(lost.counts(),{reads:2,writes:1});
});
test('invalid receipt never shows success even if separate evidence is positive',async()=>{
  const h=harness(review,recorded(),async()=>({status:201,body:{...receipt(),sourceTermId:uuid(30)}}));
  assert.deepEqual(await h.run(),{kind:'uncertain'});assert.deepEqual(h.counts(),{reads:2,writes:1});
  const rejected=harness(review,recorded(),async()=>({status:409,body:null}));
  assert.deepEqual(await rejected.run(),{kind:'uncertain'});assert.equal(rejected.counts().writes,1);
});
test('current authorization loss suppresses positive status and initial loss submits nothing',async()=>{
  let posted=0,reads=0;
  assert.deepEqual(await runReviewedCopy(envelope,async()=>{reads++;return review;},async()=>{posted++;return {status:201,body:receipt()};},async()=>false),
    {kind:'unavailable'});
  assert.equal(posted,0);assert.equal(reads,0);
  let checks=0;
  assert.deepEqual(await runReviewedCopy(envelope,async()=>++reads===1?review:recorded(),async()=>{posted++;return {status:201,body:receipt()};},
    async()=>++checks<3),{kind:'uncertain'});assert.equal(posted,1);
});
test('encrypted review is bound to session and exact school, rejects tampering',async()=>{
  const key=randomBytes(32),token='fictional-session-token';
  const value=await sealCopyReview(key,token,envelope);
  assert.deepEqual(await openCopyReview(key,token,scope.school,value),envelope);
  assert.equal(await openCopyReview(key,'other-token',scope.school,value),null);
  assert.equal(await openCopyReview(key,token,uuid(30),value),null);
  assert.equal(await openCopyReview(key,token,scope.school,(value[0]==='a'?'b':'a')+value.slice(1)),null);
});
