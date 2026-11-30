'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { applicationSchema, formRoute } from '../../../../../lib/applicant-contracts';
import { submitApplication } from '../../../../../lib/applicant-api';

export type ApplicationState =
  | {kind: 'idle' | 'success' | 'unconfirmed'; message?: string}
  | {kind: 'error'; message?: string; reviewDetails?: true};

export async function applyForSchool(rawSchool: string, rawForm: string, _previous: ApplicationState, fields: FormData): Promise<ApplicationState> {
  if ((await headers()).get('origin') !== appOrigin()) return {kind: 'error', message: 'Request not allowed.'};
  const route = formRoute.safeParse({slug:rawSchool,formKey:rawForm});
  const entries = Array.from(fields.entries()).filter(([key,value]) => key.startsWith('q:') && value !== '');
  if (entries.length>8 || new Set(entries.map(([key])=>key)).size!==entries.length || fields.get('reviewed')!=='yes')
    return {kind: 'error', message: 'Review your details before submitting.'};
  const data = applicationSchema.safeParse({applicantName:fields.get('applicantName'),
    answers:Object.fromEntries(entries.map(([key,value])=>[key.slice(2),value]))});
  if (!route.success || !data.success) return {kind: 'error', message: 'Check the name and selected answers.'};
  const token = await sessionToken();
  if (!token) return {kind: 'error', message: 'Sign in again before using this form.'};
  try {
    await submitApplication(token,route.data.slug,route.data.formKey,data.data);
    revalidatePath('/schools/'+route.data.slug+'/apply/'+route.data.formKey);
    return {kind: 'success', message: 'Application received. Check application status for your reference number.'};
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status===403) return {kind:'error',message:'Use a verified account email before applying.'};
      if (cause.status===401) return {kind:'error',message:'Sign in again before submitting.'};
      if (cause.status===400) return {kind:'error',reviewDetails:true,message:'Check that you answered all required questions using the options provided.'};
      if (cause.status===404) return {kind:'error',message:'This school is no longer accepting applications on this form.'};
    }
    return {kind:'unconfirmed',message:'We could not confirm submission. Check application status for a receipt before trying again.'};
  }
}
