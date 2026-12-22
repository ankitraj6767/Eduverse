'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {reviewedModuleConfirm,reviewedModuleCheck,reviewedModuleManualCheck,runReviewedModule,verifyReviewedModuleReceipt,verifyReviewedModuleReview,type ReviewedModuleOutcome} from '../../../../../lib/reviewed-module-change-contracts';
import {openReviewedModule} from '../../../../../lib/reviewed-module-change-ticket';
import {currentReviewedModuleManager,moduleReviewActor,knownModuleSetting,readReviewedModule,readReviewedModuleReceipt,submitReviewedModule} from '../../../../../lib/reviewed-module-change-api';
import {moduleEpochFence} from '../../../../../lib/module-epoch-fence';

async function authorized(token:string,school:string){return token===await sessionToken()&&
  !!await currentReviewedModuleManager(token,school)&&token===await sessionToken();}
export async function confirmReviewedModule(raw:unknown):Promise<ReviewedModuleOutcome>{
  const input=reviewedModuleConfirm.safeParse(raw);
  if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
  const token=await sessionToken();if(!token)return {kind:'unavailable'};
  const value=await openReviewedModule(key(),token,{school:input.data.school,module:input.data.module},input.data.selection);
  if(!value)return {kind:'stale'};
  const actor=moduleReviewActor(token);if(!actor)return {kind:'unavailable'};
  const {scope,review,epoch}=value;
  let attempt:ReturnType<typeof moduleEpochFence.begin>=null;
  try{
    const outcome=await runReviewedModule(review,()=>readReviewedModule(token,scope,actor),
      ()=>readReviewedModuleReceipt(token,scope,review),()=>submitReviewedModule(token,scope,review),
      ()=>authorized(token,scope.school),()=>{attempt=moduleEpochFence.begin(scope.school,scope.module,review.beforeRevision,epoch,review.operationId);return !!attempt;});
    if(outcome.kind==='recorded'){
      moduleEpochFence.verify(scope.school,scope.module,review.operationId,outcome.receipt.recordedRevision);
      if(attempt)moduleEpochFence.settle(attempt,'known',outcome.receipt.recordedRevision);
    }else if(attempt)moduleEpochFence.settle(attempt,'uncertain');
    return outcome;
  }catch{
    if(attempt)moduleEpochFence.settle(attempt,'uncertain');
    return {kind:'uncertain'};
  }
}
export async function checkReviewedModule(raw:unknown):Promise<ReviewedModuleOutcome>{
  try{
    const input=reviewedModuleCheck.safeParse(raw);if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const value=await openReviewedModule(key(),token,{school:input.data.school,module:input.data.module},input.data.selection);
    if(!value||!await authorized(token,value.scope.school))return {kind:'unavailable'};
    const {scope,review}=value;
    const wire=await readReviewedModuleReceipt(token,scope,review);
    if(wire===null||!await authorized(token,scope.school))return {kind:'uncertain'};
    const receipt=verifyReviewedModuleReceipt(wire,review);
    moduleEpochFence.verify(scope.school,scope.module,review.operationId,receipt.recordedRevision);
    return {kind:'recorded',receipt};
  }catch{return {kind:'uncertain'};}
}

export async function checkKnownModuleHistory(raw:unknown):Promise<ReviewedModuleOutcome>{
  try{
    const input=reviewedModuleManualCheck.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {scope,review}=input.data,actor=moduleReviewActor(token);
    if(!actor||!await authorized(token,scope.school)||!await knownModuleSetting(token,scope))return {kind:'unavailable'};
    const exact=verifyReviewedModuleReview(review,scope,actor);
    const wire=await readReviewedModuleReceipt(token,scope,exact);
    if(wire===null||!await authorized(token,scope.school))return {kind:'uncertain'};
    const receipt=verifyReviewedModuleReceipt(wire,exact);
    moduleEpochFence.verify(scope.school,scope.module,exact.operationId,receipt.recordedRevision);
    return {kind:'recorded',receipt};
  }catch{return {kind:'uncertain'};}
}
