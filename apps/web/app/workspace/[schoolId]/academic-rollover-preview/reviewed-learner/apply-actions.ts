'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../lib/api';
import {appOrigin,key} from '../../../../../lib/auth';
import {learnerApplyScope,learnerApplyId,learnerApplyProof,canConfirmLearnerRollover,sameLearnerApplyProof,
  type LearnerApplyReceipt,type LearnerApplyReview} from '../../../../../lib/academic-rollover-apply-contracts';
import {openLearnerApplyReview} from '../../../../../lib/academic-rollover-apply-ticket';
import {readIndividualRolloverProof} from '../../../../../lib/academic-rollover-learner-review-api';
import {applyExactLearnerRollover,observeRecordedRolloverTarget} from '../../../../../lib/academic-rollover-apply-api';
import type {LearnerReviewScope} from '../../../../../lib/academic-rollover-learner-review-contracts';
import {individualRolloverAccess} from './access';

type Failure={kind:'invalid'|'unavailable'|'uncertain';message:string};
export type LearnerApplyResult={kind:'idle'}|Failure|{kind:'recorded';receipt:LearnerApplyReceipt};
export type RecordedTargetResult={kind:'idle'}|Failure|{kind:'matching';learner:string}|{kind:'not-matching';message:string};
const invalid:Failure={kind:'invalid',message:'Confirm the exact learner and class selection before requesting a change.'};
const unavailable:Failure={kind:'unavailable',message:'Current ready review or action authority could not be verified. No new promotion is confirmed.'};
const uncertain:Failure={kind:'uncertain',message:'The promotion could not be confirmed. Check the recorded target without resending the change.'};
const matchingFailure:RecordedTargetResult={kind:'not-matching',message:'A matching recorded target was not observed. This does not establish that an interrupted request failed.'};
const validOrigin=async()=>(await headers()).get('origin')===appOrigin();

async function observe(scope:LearnerReviewScope,learner:string,token:string,requireApply=false){
  const before=await individualRolloverAccess(scope.school);
  if(before.token!==token||(requireApply&&!canConfirmLearnerRollover(before.school.permissions)))throw new Error('Current authority changed');
  const matches=await observeRecordedRolloverTarget(token,scope,learner);
  const after=await individualRolloverAccess(scope.school);
  if(after.token!==token||(requireApply&&!canConfirmLearnerRollover(after.school.permissions)))throw new Error('Current authority changed');
  return matches;
}

export async function confirmReviewedLearnerRollover(raw:LearnerReviewScope,ticket:string,form:FormData):Promise<LearnerApplyResult>{
  const scope=learnerApplyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||typeof ticket!=='string'||ticket.length>4096||
    form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return invalid;
  let reviewed:LearnerApplyReview|null,token:string;
  try{
    const before=await individualRolloverAccess(scope.data.school);
    token=before.token;
    if(!canConfirmLearnerRollover(before.school.permissions))return unavailable;
    reviewed=await openLearnerApplyReview(key(),token,scope.data,ticket);
    if(!reviewed)return unavailable;
    const ready=learnerApplyProof.safeParse(await readIndividualRolloverProof(token,scope.data,reviewed.learner));
    const after=await individualRolloverAccess(scope.data.school);
    if(!ready.success||!sameLearnerApplyProof(ready.data,reviewed.proof)||after.token!==token||
      !canConfirmLearnerRollover(after.school.permissions))return unavailable;
  }catch{return unavailable;}
  let receipt:LearnerApplyReceipt;
  try{
    // One explicitly confirmed POST. No retry on conflict or interruption.
    // The backend independently observes current actor, school, scope, time,
    // placement and fingerprint under its mutation locks.
    receipt=await applyExactLearnerRollover(token,reviewed);
  }catch(cause){
    if(cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status))return unavailable;
    return uncertain;
  }
  try{
    if(!await observe(scope.data,reviewed.learner,token,true))return uncertain;
    return {kind:'recorded',receipt};
  }catch{return uncertain;}
}

export async function checkReviewedPromotionTarget(raw:LearnerReviewScope,ticket:string):Promise<RecordedTargetResult>{
  const scope=learnerApplyScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||typeof ticket!=='string'||ticket.length>4096)return invalid;
  try{
    const access=await individualRolloverAccess(scope.data.school);
    const review=await openLearnerApplyReview(key(),access.token,scope.data,ticket);
    if(!review)return unavailable;
    return await observe(scope.data,review.learner,access.token)?{kind:'matching',learner:review.learner}:matchingFailure;
  }catch{return uncertain;}
}

export async function checkKnownPromotionTarget(raw:LearnerReviewScope,form:FormData):Promise<RecordedTargetResult>{
  const scope=learnerApplyScope.safeParse(raw),learner=learnerApplyId.safeParse(form.get('learner'));
  if(!await validOrigin()||!scope.success||!learner.success||form.getAll('learner').length!==1)return invalid;
  try{
    const access=await individualRolloverAccess(scope.data.school);
    return await observe(scope.data,learner.data,access.token)?{kind:'matching',learner:learner.data}:matchingFailure;
  }catch{return uncertain;}
}
