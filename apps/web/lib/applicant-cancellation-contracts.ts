import {z} from 'zod';
import {applicantFormKey,applicantSchool} from './applicant-contracts.ts';

export const applicantCancellationScope=z.strictObject({slug:applicantSchool,formKey:applicantFormKey});
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
export const applicantCancellationSelection=applicantCancellationScope.extend({expectedRevision});
export const applicantCancellationContext=z.strictObject({
  outcome:z.enum(['OPEN','ADMITTED','REJECTED','WITHDRAWN']),revision,canCancel:z.boolean(),
}).refine(({outcome,revision,canCancel})=>!canCancel||(outcome==='OPEN'&&expectedRevision.safeParse(revision).success));
export const applicantCancellationReceipt=z.strictObject({outcome:z.literal('WITHDRAWN'),revision});
export type ApplicantCancellationScope=z.output<typeof applicantCancellationScope>;
export type ApplicantCancellationSelection=z.output<typeof applicantCancellationSelection>;
export function applicantCancellationPath(raw:ApplicantCancellationScope,review=false){
  const {slug,formKey}=applicantCancellationScope.parse(raw);
  return '/schools/'+slug+'/apply/'+formKey+(review?'/cancel':'');
}
export function parseApplicantCancellationReceipt(raw:unknown,reviewed:number){
  const result=applicantCancellationReceipt.parse(raw);
  if(result.revision!==expectedRevision.parse(reviewed)+1)throw Error('Unexpected cancellation receipt revision.');
  return result;
}
