'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { redirect } from 'next/navigation';
import { ApiError } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { intake, moveInput, enrollmentInput } from '../../../../lib/admission-contracts';
import { createCase, moveCase } from '../../../../lib/admissions';
import { enrollReviewedCase } from '../../../../lib/reviewed-admission-enrollment';
import { enrollmentCheckPath, sealEnrollmentCheck } from '../../../../lib/admission-enrollment-check';

export type AdmissionState = { message?: string; enrollmentCheck?: string; kind: 'idle' | 'error' | 'success' | 'conflict' | 'unconfirmed' };
const error = (message: string): AdmissionState => ({kind: 'error', message});

async function session() {
  if ((await headers()).get('origin') !== appOrigin()) return null;
  return sessionToken();
}

export async function addAdmissionCase(school: string, _state: AdmissionState, form: FormData): Promise<AdmissionState> {
  const id = schoolIdSchema.safeParse(school);
  const input = intake.safeParse({
    pipelineId: form.get('pipelineId'), reference: form.get('reference'), applicantName: form.get('applicantName'),
  });
  if (!id.success || !input.success) return error('Check the pipeline, case reference and applicant name.');
  const token = await session();
  if (!token) return error('Sign in again before adding a case.');
  let created;
  try {
    created = await createCase(token, id.data, input.data);
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return error('Check the pipeline, case reference and applicant name.');
      if (cause.status === 401) return error('Sign in again before adding a case.');
      if (cause.status === 409) return error('That case reference is already in use.');
      if (cause.status === 404) return error('This pipeline is not available for the selected school.');
      if (cause.status === 403) return error('You do not have permission to add an admission case.');
    }
    return {kind: 'unconfirmed', message: 'We could not confirm whether the case was created. Check the admissions list before trying again.'};
  }
  const root = '/workspace/' + school + '/admissions';
  revalidatePath(root);
  redirect(root + '/' + created.id);
}

export async function changeAdmissionCase(school: string, caseId: string, operation: 'move' | 'enroll', _state: AdmissionState, form: FormData, returnContext?: unknown): Promise<AdmissionState> {
  if (!schoolIdSchema.safeParse(school).success || !schoolIdSchema.safeParse(caseId).success) return error('Case not available.');
  const token = await session();
  if (!token) return error('Sign in again before saving this case.');
  let attemptedNumber:string|undefined;
  try {
    if (operation === 'move') {
      const input = moveInput.safeParse({targetStage: form.get('targetStage'), expectedRevision: form.get('revision')});
      if (!input.success) return error('Choose a valid next stage.');
      await moveCase(token, school, caseId, input.data);
    } else if (operation === 'enroll') {
      const input = enrollmentInput.safeParse({studentNumber: form.get('studentNumber'), expectedRevision: form.get('revision')});
      if (!input.success) return error('Enter a valid student number.');
      await enrollReviewedCase(token, school, caseId, input.data, () => { attemptedNumber=input.data.studentNumber; });
    } else return error('Request not allowed.');
    const root = '/workspace/' + school + '/admissions';
    revalidatePath(root);
    revalidatePath(root + '/' + caseId);
    if (operation === 'enroll') revalidatePath('/workspace/' + school);
    return {kind: 'success', message: operation === 'move' ? 'Admission case updated.' : 'An enrollment is recorded for this case and student number.'};
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 409) return {kind: 'conflict', message: 'The case changed or the student number is already in use. Reload before retrying.'};
      if (cause.status === 422) return error(operation === 'move' ? 'That stage is not an allowed next step.' : 'Approve this case before enrollment.');
      if (cause.status === 403) return error('You do not have permission to save this change.');
      if (cause.status === 404) return error('This case is not available in this school.');
    }
    if(operation==='enroll'&&!attemptedNumber)return error('Current enrollment could not be verified. No enrollment was sent. Reload this case before continuing.');
    // The request may have committed even though no verified response reached us.
    if(attemptedNumber&&(!(cause instanceof ApiError)||cause.status>=500)){
      try{
        const selection=await sealEnrollmentCheck(key(),token,school,caseId,attemptedNumber,returnContext);
        return {kind:'unconfirmed',message:'Could not confirm enrollment. Check for a matching recorded enrollment before trying again.',
          enrollmentCheck:enrollmentCheckPath(school,caseId,selection)};
      }catch{
        // The ordinary full-case reload remains available if the exact link cannot be prepared.
      }
    }
    return {kind: 'unconfirmed', message: 'Could not confirm the change. Reload the case and check the current status before trying again.'};
  }
}
