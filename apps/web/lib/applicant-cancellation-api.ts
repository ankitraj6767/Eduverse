import 'server-only';

import {ApiError,response} from './api';
import {applicantCancellationContext,applicantCancellationScope,applicantCancellationSelection,parseApplicantCancellationReceipt,
  type ApplicantCancellationScope,type ApplicantCancellationSelection} from './applicant-cancellation-contracts';

const path=(scope:ApplicantCancellationScope)=>'/api/v1/public/schools/'+scope.slug+'/admission-forms/'+scope.formKey+'/my-application/cancellation';
export async function getApplicantCancellation(token:string,raw:ApplicantCancellationScope){
  const selected=applicantCancellationScope.parse(raw);
  const result=await response(path(selected),token);
  // Only the full synchronous read can establish an outcome or a review revision.
  if(result.status!==200||result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new ApiError(502);
  }
  return applicantCancellationContext.parse(await result.json());
}
export async function cancelApplicantApplication(token:string,raw:ApplicantCancellationSelection){
  const selected=applicantCancellationSelection.parse(raw);
  const reply=await response(path(selected),token,{expectedRevision:selected.expectedRevision},'PUT');
  // An accepted or partial response cannot confirm a synchronous cancellation,
  // even when the body resembles the expected receipt.
  if(reply.status!==200||reply.headers.has('Content-Range')){
    await reply.body?.cancel().catch(()=>{});
    throw new ApiError(502);
  }
  return parseApplicantCancellationReceipt(await reply.json(),selected.expectedRevision);
}
