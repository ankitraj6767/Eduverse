import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {attendanceSourceMessages,canCompareReleasedAttendance,canReviewReleasedReportSources,examSourceMarker,examSourceMessages,parseReleasedReportSources,
  releasedAttendanceMessage,releasedReportReviewPath,releasedReportSourceQueryParams,releasedReportSources,reportSourceQuery,reportSourcesMatchRelease} from '../lib/report-card-source-review-contracts.ts';
import {openReportSourceReview,sealReportSourceReview} from '../lib/report-card-source-review-ticket.ts';

const id=(n:number)=>'f92a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),termId:id(3),studentId:id(4)};
const sample={version:2,examSources:'NEWER_RELEASED_REFERENCE',attendanceSources:'NOT_VERSIONED'};

test('source review requires both existing report publication and academic management independently',()=>{
  assert.equal(canReviewReleasedReportSources(['reports.cards.publish','academics.manage']),true);
  assert.equal(canReviewReleasedReportSources(['reports.cards.publish','academics.read']),false);
  assert.equal(canReviewReleasedReportSources(['reports.cards.draft','academics.manage']),false);
  assert.equal(canReviewReleasedReportSources(['exams.manage','exams.marks.publish']),false);
});

test('closed released markers reject any extra values, mismatched version or new status',()=>{
  const parsed=releasedReportSources.parse(sample);
  assert.deepEqual(parsed,sample);
  assert.equal(reportSourcesMatchRelease(parsed,2),true);
  assert.equal(reportSourcesMatchRelease(parsed,4),false);
  for(const bad of [{score:76},{currentDraftVersion:4},{studentName:'private'},{examSources:'CURRENT'},{attendanceSources:'CURRENT'},{version:0}])
    assert.equal(releasedReportSources.safeParse({...sample,...bad}).success,false);
  for(const marker of examSourceMarker.options)assert.ok(examSourceMessages[marker].detail);
  assert.notEqual(examSourceMessages.WITHDRAWN_REFERENCE.label,examSourceMessages.NEWER_RELEASED_REFERENCE.label);
  assert.match(attendanceSourceMessages.NOT_VERSIONED.detail,/no comparable captured/);
});

test('sealed source review preserves exact released version, school/year/term/learner and actor',async()=>{
  const key=randomBytes(32);
  const picked={...scope,version:2};
  const ticket=await sealReportSourceReview(key,'fixture-a',picked);
  assert.match(releasedReportReviewPath(scope,ticket),/\/review\/released-sources\?review=/);
  assert.deepEqual(await openReportSourceReview(key,'fixture-a',scope,ticket),picked);
  assert.equal(await openReportSourceReview(key,'fixture-a',{...scope,schoolId:id(9)},ticket),null);
  assert.equal(await openReportSourceReview(key,'fixture-a',{...scope,termId:id(9)},ticket),null);
  assert.equal(await openReportSourceReview(key,'fixture-a',{...scope,studentId:id(9)},ticket),null);
  assert.equal(await openReportSourceReview(key,'fixture-b',scope,ticket),null);
});

test('attendance opt-in is strict, not implied by the selected release or report scope',()=>{
  const review='a'.repeat(40);
  assert.deepEqual(reportSourceQuery.parse({review}),{review});
  assert.deepEqual(reportSourceQuery.parse({review,compareAttendance:'true'}),{review,compareAttendance:'true'});
  for(const value of ['false','True','yes',['true','true'],true]){
    assert.equal(reportSourceQuery.safeParse({review,compareAttendance:value}).success,false);
  }
  assert.equal(canCompareReleasedAttendance(['reports.cards.publish','academics.manage']),false);
  assert.equal(canCompareReleasedAttendance(['reports.cards.publish','academics.read','attendance.read']),false);
  assert.equal(canCompareReleasedAttendance(['reports.cards.publish','academics.manage','attendance.read']),true);
  assert.equal(String(releasedReportSourceQueryParams(2)),'version=2');
  assert.equal(String(releasedReportSourceQueryParams(2,true)),'version=2&compareAttendance=true');
});

test('passive sentinel is not an evidence claim, and explicit result is closed',()=>{
  assert.equal(releasedAttendanceMessage('NOT_VERSIONED',false).label,'Not checked');
  assert.equal(releasedAttendanceMessage('NOT_VERSIONED',true).label,'Not versioned');
  assert.equal(releasedAttendanceMessage('NOT_INCLUDED',false).label,'Not included');
  for(const attendanceSources of ['CAPTURED_ROWS_MATCH','CAPTURED_ROWS_DIFFER','UNAVAILABLE']){
    const wire={...sample,attendanceSources};
    assert.throws(()=>parseReleasedReportSources(wire,2),/Unexpected attendance comparison/);
    assert.deepEqual(parseReleasedReportSources(wire,2,true),wire);
    assert.throws(()=>parseReleasedReportSources(wire,3,true),/version/);
    assert.throws(()=>parseReleasedReportSources({...wire,rowCount:20},2,true));
    assert.throws(()=>parseReleasedReportSources({...wire,hash:'synthetic'},2,true));
  }
});
