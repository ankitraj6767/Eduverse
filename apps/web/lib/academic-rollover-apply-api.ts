import 'server-only';
import {response} from './api';
import {privateReviewJson} from './academic-rollover-learner-review-api';
import {learnerApplyId,learnerApplyScope,learnerApplyReview,learnerApplyReceipt,matchesLearnerApplyReceipt,recordedRolloverTarget,
  type LearnerApplyReview} from './academic-rollover-apply-contracts';
import type {LearnerReviewScope} from './academic-rollover-learner-review-contracts';

const base=(scope:LearnerReviewScope)=>'/api/v1/schools/'+scope.school+'/academic-years/'+scope.sourceYearId+'/classes/'+scope.sourceClassId;
export async function applyExactLearnerRollover(token:string,raw:LearnerApplyReview){
  const review=learnerApplyReview.parse(raw),scope=review.scope;
  const receipt=learnerApplyReceipt.parse(await privateReviewJson(await response(
    base(scope)+'/rollover-review/students/'+review.learner+'/apply',token,{
      targetYearId:scope.targetYearId,targetClassId:scope.targetClassId,fingerprint:review.proof.fingerprint,confirmed:true,
    },'POST'),201));
  if(!matchesLearnerApplyReceipt(receipt,review))throw new Error('Unverified exact rollover receipt');
  return receipt;
}

export async function observeRecordedRolloverTarget(token:string,raw:LearnerReviewScope,learner:string){
  const scope=learnerApplyScope.parse(raw),student=learnerApplyId.parse(learner);
  const query=new URLSearchParams({targetYearId:scope.targetYearId,targetClassId:scope.targetClassId});
  const proof=recordedRolloverTarget.parse(await privateReviewJson(await response(
    base(scope)+'/rollover-preview/students/'+student+'?'+query,token)));
  // The native exact source-class reason checks existing matching promotion.
  // It returns no actor or timestamp and uses a bounded cohort snapshot.
  return proof.reason==='ALREADY_PROMOTED';
}
