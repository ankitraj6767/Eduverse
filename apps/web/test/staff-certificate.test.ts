import assert from 'node:assert/strict';
import {test} from 'node:test';
import {CERT_DRAFT,CERT_REVIEW,CERT_PUBLISH,certActionCapabilities,certCapability,certDraftInput,certificateGrants,
  certRevisionInput,certificateSnapshot,canChangeCertificate,certificatePath,sameCertificateSnapshot,staffCertificate}
  from '../lib/staff-certificate-contracts.ts';
const schoolId='d4462995-1d82-456d-94de-825f69d1444e',studentId='22ae9cbb-1cee-4ef1-9240-0f758cf19753',
  year='ca72df99-0bfb-47b9-8884-59f3de37bb50',id='f5c7441b-0c20-48f1-b5b0-259c893b90fc';
const caps={canDraft:true,canReview:true,canPublish:true,schoolToday:'2026-11-27',schoolLabel:'Fictional School',studentLabel:'Fictional Student',
  eligibleYears:[{academicYearId:year,academicYearLabel:'Current year',classLabel:'Fictional Class',section:'A'}]};
const snapshot=certificateSnapshot(certCapability.parse(caps),year)!;
const draft=staffCertificate.parse({...snapshot,id,kind:'BONAFIDE',reference:'BONA/2026-1',state:'DRAFT',issuedOn:null,revision:0});
test('only exact verified current placements are usable, references use canonical uppercase without arbitrary text',()=>{
  assert.equal(certificateSnapshot(certCapability.parse(caps),schoolId),null);
  assert(!certCapability.safeParse({...caps,canDraft:false}).success);
  assert(!certCapability.safeParse({...caps,eligibleYears:[...caps.eligibleYears,...caps.eligibleYears]}).success);
  assert.deepEqual(certDraftInput.parse({academicYearId:year,reference:' bona/2026-1 '}),{academicYearId:year,reference:'BONA/2026-1'});
  for(const reference of ['.leading','not a code','\u00e9','X'.repeat(41)])assert(!certDraftInput.safeParse({academicYearId:year,reference}).success);
  assert.equal(certificatePath({schoolId,studentId},id),'/workspace/'+schoolId+'/students/'+studentId+'/certificates/'+id);
});
test('state, independently held capability and per-record actor eligibility all constrain transitions',()=>{
  const grants=certificateGrants(certCapability.parse(caps),[CERT_DRAFT,CERT_REVIEW,CERT_PUBLISH]);
  assert(!canChangeCertificate(draft,'approval',grants,{canApprove:false,canRelease:false,canWithdraw:false}));
  assert(canChangeCertificate(draft,'approval',grants,{canApprove:true,canRelease:false,canWithdraw:false}));
  assert(!canChangeCertificate(draft,'release',grants,{canApprove:false,canRelease:true,canWithdraw:false}));
  assert(!canChangeCertificate({...draft,state:'APPROVED'},'release',certificateGrants(certCapability.parse(caps),[CERT_REVIEW]),
    {canApprove:false,canRelease:true,canWithdraw:false}));
  assert(!canChangeCertificate({...draft,state:'WITHDRAWN'},'withdrawal',grants,{canApprove:false,canRelease:false,canWithdraw:true}));
  assert(!certActionCapabilities.safeParse({canApprove:true,canRelease:false,canWithdraw:false,actorSubject:'excluded'}).success);
});
test('captured snapshot and issued school-local date are immutable metadata; actor fields never parse',()=>{
  assert(sameCertificateSnapshot(draft,snapshot));
  assert(!sameCertificateSnapshot(draft,{...snapshot,section:'B'}));
  assert(!staffCertificate.safeParse({...draft,creatorSubject:'excluded'}).success);
  assert(!staffCertificate.safeParse({...draft,issuedOn:'2026-11-27'}).success);
  assert(!staffCertificate.safeParse({...draft,state:'RELEASED'}).success);
  assert(staffCertificate.safeParse({...draft,state:'WITHDRAWN',issuedOn:'2026-11-26'}).success); // The school timezone can change between events.
  assert(staffCertificate.safeParse({...draft,state:'WITHDRAWN',issuedOn:'2026-11-27'}).success);
  assert(!certRevisionInput.safeParse(String(Number.MAX_SAFE_INTEGER)).success);
});
