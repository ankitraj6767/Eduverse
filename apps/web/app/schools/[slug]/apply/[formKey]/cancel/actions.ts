'use server';

import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {cancelApplicantApplication,getApplicantCancellation} from '../../../../../../lib/applicant-cancellation-api';
import {openApplicantCancellation} from '../../../../../../lib/applicant-cancellation-ticket';

export type CancellationState={kind:'idle'|'success'|'error';message?:string};
const changed:CancellationState={kind:'error',message:'Cancellation was not confirmed. Return to application status to check whether the application is still open.'};
const notSent:CancellationState={kind:'error',message:'This attempt did not send a cancellation request. Return to application status to check the current outcome.'};
export async function cancelApplication(review:string,_previous:CancellationState,fields:FormData):Promise<CancellationState>{
  if((await headers()).get('origin')!==appOrigin()||fields.getAll('reviewed').length!==1||fields.get('reviewed')!=='yes')
    return {kind:'error',message:'Review and confirm the cancellation before submitting.'};
  const token=await sessionToken();
  if(!token)return changed;
  const selected=await openApplicantCancellation(key(),token,review);
  if(!selected)return changed;
  let attemptedWrite=false;
  try{
    const current=await getApplicantCancellation(token,{slug:selected.slug,formKey:selected.formKey});
    if(!current.canCancel||current.revision!==selected.expectedRevision)return changed;
    attemptedWrite=true;
    await cancelApplicantApplication(token,selected);
    return {kind:'success',message:'Application cancelled. The retained receipt is available from application status.'};
  }catch(error){
    if(error instanceof ApiError){
      // An exact context denial happened before the write was attempted.
      if(!attemptedWrite&&[401,403,404].includes(error.status))return notSent;
      if(error.status===409)return changed;
    }
    return {kind:'error',message:'Could not confirm cancellation. Return to application status before taking any further action.'};
  }
}
