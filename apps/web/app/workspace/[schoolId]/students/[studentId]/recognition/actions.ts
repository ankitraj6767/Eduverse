'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin} from '../../../../../../lib/auth';
import {advanceRecognition,draftRecognition,readExactRecognition,readRecognitionActions,readRecognitionDraftContext}
  from '../../../../../../lib/staff-recognition-api';
import {needsReview,recognitionDraftInput,recognitionId,recognitionKnownRevision,recognitionPlacement,recognitionScope,
  recognitionStateInput,recognitionTarget,recognitionTransitions,sameRecognitionPlacement,sameRecognitionReview,staffRecognitionRow,
  type RecognitionReceipt} from '../../../../../../lib/staff-recognition-contracts';
import {staffRecognitionAccess} from './access';

export type RecognitionSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:RecognitionReceipt};
const invalid:RecognitionSave={kind:'invalid',message:'Check and confirm the exact student, recognition and reviewed values.'};
const stale:RecognitionSave={kind:'stale',message:'This recognition or current placement changed, or the transition is no longer permitted. Verify the exact record before trying again.'};
function error(cause:unknown,writing:boolean):RecognitionSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing recognition.'};
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact student placement or recognition is not available for the requested action.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return invalid;
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify the exact record before trying again; no automatic retry was made.'}:
    {kind:'invalid',message:'The exact reviewed details could not be rechecked. Nothing was submitted.'};
}
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
export async function saveRecognitionDraft(rawScope:unknown,rawPlacement:unknown,form:FormData):Promise<RecognitionSave>{
  if(!await confirmed(form))return invalid;
  const scope=recognitionScope.safeParse(rawScope),placement=recognitionPlacement.safeParse(rawPlacement);
  if(!scope.success||!placement.success)return invalid;
  const body=recognitionDraftInput.safeParse({academicYearId:placement.data.academicYearId,kind:form.get('kind'),title:form.get('title')});
  if(!body.success)return invalid;
  const access=await staffRecognitionAccess(scope.data.schoolId,'canDraft');
  try{
    const context=await readRecognitionDraftContext(access.token,scope.data);
    if(!context.placements.some(row=>sameRecognitionPlacement(placement.data,row)))return stale;
  }catch(cause){return error(cause,false);}
  try{
    const receipt=await draftRecognition(access.token,scope.data,body.data);
    return {kind:'saved',receipt,message:'Positive recognition drafted. It is not yet visible to the learner or guardian.'};
  }catch(cause){return error(cause,true);}
}
export async function changeKnownRecognition(rawScope:unknown,rawPrior:unknown,form:FormData):Promise<RecognitionSave>{
  if(!await confirmed(form))return invalid;
  const scope=recognitionScope.safeParse(rawScope),prior=staffRecognitionRow.nullable().safeParse(rawPrior);
  const target=recognitionTarget.safeParse(form.get('target'));
  if(!scope.success||!prior.success||!target.success)return invalid;
  const record=recognitionId.safeParse(prior.data?.id??form.get('record'));
  const revision=recognitionKnownRevision.safeParse(prior.data?String(prior.data.revision):form.get('expectedRevision'));
  if(!record.success||!revision.success)return invalid;
  const body=recognitionStateInput.safeParse({state:target.data,expectedRevision:revision.data});
  if(!body.success)return invalid;
  const access=await staffRecognitionAccess(scope.data.schoolId,needsReview(target.data)?'canReview':'canPublish');
  if(access.grants.canRead!==!!prior.data)return invalid;
  if(prior.data){
    try{
      const fresh=await readExactRecognition(access.token,scope.data,record.data);
      if(!sameRecognitionReview(fresh,prior.data))return stale;
      const choices=await readRecognitionActions(access.token,scope.data,record.data);
      if(!recognitionTransitions(access.grants,fresh,choices).includes(target.data))return stale;
    }catch(cause){return error(cause,false);}
  }
  try{
    const receipt=await advanceRecognition(access.token,scope.data,record.data,body.data);
    return {kind:'saved',receipt,message:receipt.state==='RELEASED'?'Recognition released to verified learner and guardian views only. No notice was sent.':
      receipt.state==='WITHDRAWN'?'Recognition withdrawn from learner and guardian views. No notice was sent.':'Recognition review recorded. No notice was sent.'};
  }catch(cause){return error(cause,true);}
}
