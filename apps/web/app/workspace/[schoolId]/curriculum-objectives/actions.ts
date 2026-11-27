'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {getObjectiveContext,getObjectiveDraft,getPublishedObjectives,writeObjectiveDraft,writeObjectivePointer} from '../../../../lib/curriculum-objective-api';
import {matchesObjectiveWithdrawalPointer,objectiveAction,objectiveContext,objectiveDraft,objectiveDraftUpdate,objectivePointerUpdate,
  objectivePublished,objectiveScope,sameObjectiveContext,sameObjectiveDraft,sameObjectivePublication,
  sameObjectiveText,type ObjectiveReceipt} from '../../../../lib/curriculum-objective-contracts';
import {schoolObjectiveAccess} from './access';

export type ObjectiveSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:ObjectiveReceipt};
const invalid:ObjectiveSave={kind:'invalid',message:'Review and confirm this exact academic scope, objective list and current revision.'};
const withdrawn='Reviewed objectives withdrawn. The private draft remains unchanged. No notice was sent.';
const stale:ObjectiveSave={kind:'stale',message:'The exact snapshot, revision or publication eligibility changed. Reload this scope and review before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function error(cause:unknown,writing:boolean):ObjectiveSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing curriculum objectives.'};
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact academic scope or snapshot is not available for the requested action.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return {kind:'invalid',message:'Use 1–12 short plain-text objectives without personal details, links, contacts or markup.'};
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify this exact workspace before trying again. No automatic retry was made.'}:
    {kind:'invalid',message:'The reviewed academic scope or snapshot could not be rechecked. Nothing was submitted.'};
}
export async function saveReviewedObjectives(rawScope:unknown,rawContext:unknown,rawPrior:unknown,rawDraft:unknown,form:FormData):Promise<ObjectiveSave>{
  if(!await confirmed(form))return invalid;
  const scope=objectiveScope.safeParse(rawScope),context=objectiveContext.safeParse(rawContext),before=objectiveDraft.nullable().safeParse(rawPrior),input=objectiveDraftUpdate.safeParse(rawDraft);
  if(!scope.success||!context.success||!before.success||!input.success)return invalid;
  const access=await schoolObjectiveAccess(scope.data.schoolId,'canDraft'),prior=before.data;
  if((prior?.revision??0)!==input.data.expectedRevision||(prior&&sameObjectiveText(prior.objectives,input.data.objectives)))return invalid;
  try{
    if(!sameObjectiveContext(context.data,await getObjectiveContext(access.token,scope.data)))return stale;
    const fresh=await getObjectiveDraft(access.token,scope.data);
    if(prior?(!fresh||!sameObjectiveDraft(prior,fresh)):!!fresh)return stale;
  }catch(cause){return error(cause,false);}
  try{
    const receipt=await writeObjectiveDraft(access.token,scope.data,input.data);
    if(receipt.snapshotId===prior?.snapshotId)throw Error('No new objective draft snapshot confirmed');
    return {kind:'saved',receipt,message:'Private objectives draft saved. Published objectives did not change.'};
  }catch(cause){return error(cause,true);}
}
export async function moveReviewedObjectives(rawScope:unknown,rawContext:unknown,rawAction:unknown,rawPointer:unknown,rawReview:unknown,form:FormData):Promise<ObjectiveSave>{
  if(!await confirmed(form))return invalid;
  const scope=objectiveScope.safeParse(rawScope),context=objectiveContext.safeParse(rawContext),action=objectiveAction.safeParse(rawAction),
    prior=objectiveDraft.safeParse(rawPointer),review=objectivePublished.safeParse(rawReview);
  if(!scope.success||!context.success||!action.success||!prior.success||!review.success)return invalid;
  const access=await schoolObjectiveAccess(scope.data.schoolId,'canPublish'),publish=action.data==='publish';
  let fresh;
  try{
    if(!sameObjectiveContext(context.data,await getObjectiveContext(access.token,scope.data)))return stale;
    fresh=await getObjectiveDraft(access.token,scope.data);
    if(!fresh||!sameObjectiveDraft(prior.data,fresh))return stale;
    if(publish){
      if(!fresh.canPublish||!sameObjectivePublication(fresh,review.data))return stale;
    }else{
      if(!fresh.canWithdraw||fresh.publishedId!==review.data.snapshotId)return stale;
      const current=fresh.publishedId===fresh.snapshotId?fresh:access.grants.canRead?await getPublishedObjectives(access.token,scope.data):null;
      if(!current||!sameObjectivePublication(current,review.data))return stale;
    }
  }catch(cause){return error(cause,false);}
  try{
    const receipt=await writeObjectivePointer(access.token,scope.data,action.data,{
      expectedRevision:fresh.revision,snapshotId:review.data.snapshotId,
    });
    return {kind:'saved',receipt,message:publish?'Reviewed objectives published for authorized staff only. No notice was sent.':
      withdrawn};
  }catch(cause){return error(cause,true);}
}

export async function withdrawReviewedObjectivePointer(rawScope:unknown,rawContext:unknown,rawReview:unknown,form:FormData):Promise<ObjectiveSave>{
  if(!await confirmed(form))return invalid;
  const scope=objectiveScope.safeParse(rawScope),context=objectiveContext.safeParse(rawContext),review=objectivePointerUpdate.safeParse(rawReview);
  if(!scope.success||!context.success||!review.success)return invalid;
  const access=await schoolObjectiveAccess(scope.data.schoolId,'canPublish');
  if(access.grants.canRead)return stale;
  try{
    if(!sameObjectiveContext(context.data,await getObjectiveContext(access.token,scope.data)))return stale;
    const fresh=await getObjectiveDraft(access.token,scope.data);
    if(!fresh||!matchesObjectiveWithdrawalPointer(access.grants,fresh,review.data))return stale;
  }catch(cause){return error(cause,false);}
  try{
    const receipt=await writeObjectivePointer(access.token,scope.data,'withdraw',review.data);
    return {kind:'saved',receipt,message:withdrawn};
  }catch(cause){return error(cause,true);}
}
