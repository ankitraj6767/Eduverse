import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {applicantCancellationContext,applicantCancellationPath,applicantCancellationSelection,parseApplicantCancellationReceipt}
  from '../lib/applicant-cancellation-contracts.ts';
import {openApplicantCancellation,sealApplicantCancellation} from '../lib/applicant-cancellation-ticket.ts';

const selection={slug:'synthetic-school',formKey:'enrollment-2026',expectedRevision:7};
test('exact cancellation read fails closed with extra, non-open or unrepresentable actionable fields',()=>{
  const current={outcome:'OPEN',revision:7,canCancel:true};
  assert.deepEqual(applicantCancellationContext.parse(current),current);
  assert.equal(applicantCancellationContext.parse({outcome:'ADMITTED',revision:7,canCancel:false}).canCancel,false);
  for(const changes of [{id:'case'},{reference:'do-not-return'},{outcome:'ADMITTED'},{revision:Number.MAX_SAFE_INTEGER},{revision:-1}]){
    assert.equal(applicantCancellationContext.safeParse({...current,...changes}).success,false);
  }
  assert.equal(applicantCancellationSelection.safeParse({...selection,formKey:'../review'}).success,false);
  assert.equal(applicantCancellationSelection.safeParse({...selection,expectedRevision:'7'}).success,false);
  assert.equal(applicantCancellationPath({slug:selection.slug,formKey:selection.formKey},true),'/schools/synthetic-school/apply/enrollment-2026/cancel');
});
test('acknowledgment needs exact terminal receipt plus one revision and no identity',()=>{
  assert.deepEqual(parseApplicantCancellationReceipt({outcome:'WITHDRAWN',revision:8},7),{outcome:'WITHDRAWN',revision:8});
  for(const response of [{outcome:'OPEN',revision:8},{outcome:'WITHDRAWN',revision:7},
    {outcome:'WITHDRAWN',revision:9},{outcome:'WITHDRAWN',revision:8,caseId:'private'}]){
    assert.throws(()=>parseApplicantCancellationReceipt(response,7));
  }
});
test('sealed review pins slug, form, revision and original session actor',async()=>{
  const key=randomBytes(32);
  const review=await sealApplicantCancellation(key,'fake-applicant',selection);
  assert.deepEqual(await openApplicantCancellation(key,'fake-applicant',review),selection);
  assert.equal(await openApplicantCancellation(key,'fake-different-applicant',review),null);
  assert.equal(await openApplicantCancellation(randomBytes(32),'fake-applicant',review),null);
  assert.equal(await openApplicantCancellation(key,'fake-applicant',review.slice(2)),null);
});
