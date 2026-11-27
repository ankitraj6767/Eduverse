import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {attendanceSourceMessages,canReviewReleasedReportSources,examSourceMarker,examSourceMessages,releasedReportReviewPath,releasedReportSources,
  reportSourcesMatchRelease} from '../lib/report-card-source-review-contracts.ts';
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
  assert.match(attendanceSourceMessages.NOT_VERSIONED.detail,/not checked/);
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
