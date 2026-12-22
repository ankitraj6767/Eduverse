'use server';
import {headers} from 'next/headers';
import {redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {appOrigin,key} from '../../../../../lib/auth';
import {individualRolloverPath,learnerReviewId,learnerReviewScope,type ReviewedLearnerProof} from '../../../../../lib/academic-rollover-learner-review-contracts';
import {readIndividualRolloverProof} from '../../../../../lib/academic-rollover-learner-review-api';
import {individualRolloverAccess} from './access';
import {learnerApplyScope,learnerApplyId,learnerApplyProof,canConfirmLearnerRollover} from '../../../../../lib/academic-rollover-apply-contracts';
import {sealLearnerApplyReview} from '../../../../../lib/academic-rollover-apply-ticket';

export type IndividualRolloverResult={kind:'idle'}|{kind:'invalid'|'unavailable'|'not-ready';message:string}|
  {kind:'reviewed';learner:string;proof:ReviewedLearnerProof;applyTicket?:string};
const invalid:IndividualRolloverResult={kind:'invalid',message:'Confirm one known learner UUID and the exact source and target classes. No learner was checked.'};
const unavailable:IndividualRolloverResult={kind:'unavailable',message:'A current review for the exact scope could not be verified. No learner result is shown.'};
const notReady:IndividualRolloverResult={kind:'not-ready',message:'No ready review could be confirmed for this learner and these classes. Use the separate class preview to investigate; no change was made.'};

export async function reviewIndividualRollover(raw:unknown,form:FormData):Promise<IndividualRolloverResult>{
  if((await headers()).get('origin')!==appOrigin()||form.getAll('learner').length!==1||
    form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return invalid;
  const scope=learnerReviewScope.safeParse(raw),learner=learnerReviewId.safeParse(form.get('learner'));
  if(!scope.success||!learner.success)return invalid;
  try{
    const before=await individualRolloverAccess(scope.data.school);
    const proof=await readIndividualRolloverProof(before.token,scope.data,learner.data);
    const after=await individualRolloverAccess(scope.data.school);
    if(after.token!==before.token||after.school.id!==before.school.id)return unavailable;
    const exactScope=learnerApplyScope.safeParse(raw),exactLearner=learnerApplyId.safeParse(form.get('learner'));
    const ready=learnerApplyProof.safeParse(proof);
    // A true observation alone is not authority. Require both complete
    // current membership proofs, exact canonical input, and sealed bearer binding.
    if(exactScope.success&&exactLearner.success&&ready.success&&canConfirmLearnerRollover(before.school.permissions)&&
      canConfirmLearnerRollover(after.school.permissions)){
      const applyTicket=await sealLearnerApplyReview(key(),before.token,{scope:exactScope.data,learner:exactLearner.data,proof:ready.data});
      return {kind:'reviewed',learner:learner.data,proof,applyTicket};
    }
    return {kind:'reviewed',learner:learner.data,proof};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===401)redirect('/workspace');
      if(cause.status===403)redirect(individualRolloverPath(scope.data));
      if(cause.status===409)return notReady;
    }
    return unavailable;
  }
}
