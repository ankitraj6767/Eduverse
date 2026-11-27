import 'server-only';

import {response} from './api';
import {applicantCancellationContext,applicantCancellationScope,applicantCancellationSelection,parseApplicantCancellationReceipt,
  type ApplicantCancellationScope,type ApplicantCancellationSelection} from './applicant-cancellation-contracts';

const path=(scope:ApplicantCancellationScope)=>'/api/v1/public/schools/'+scope.slug+'/admission-forms/'+scope.formKey+'/my-application/cancellation';
export async function getApplicantCancellation(token:string,raw:ApplicantCancellationScope){
  const selected=applicantCancellationScope.parse(raw);
  return applicantCancellationContext.parse(await(await response(path(selected),token)).json());
}
export async function cancelApplicantApplication(token:string,raw:ApplicantCancellationSelection){
  const selected=applicantCancellationSelection.parse(raw);
  const reply=await response(path(selected),token,{expectedRevision:selected.expectedRevision},'PUT');
  return parseApplicantCancellationReceipt(await reply.json(),selected.expectedRevision);
}
