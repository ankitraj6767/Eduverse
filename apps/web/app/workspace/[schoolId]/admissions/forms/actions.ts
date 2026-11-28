'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { changeFormPublication, createManagedForm } from '../../../../../lib/managed-admission-forms';
import { checkManagedForm, publicationInputSchema, type ManagedForm } from '../../../../../lib/managed-admission-form-contracts';

export type FormState = { kind: 'idle' | 'error' | 'success' | 'conflict' | 'unconfirmed'; messages: string[]; saved?: ManagedForm };
const fail = (message: string): FormState => ({ kind: 'error', messages: [message] });

async function authorized(raw: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: fail('Request not permitted.') };
  const school = schoolIdSchema.safeParse(raw);
  if (!school.success) return { error: fail('School workspace not available.') };
  const token = await sessionToken();
  if (!token) return { error: fail('Sign in again before making this change.') };
  const membership = (await memberships(token)).find(({ id }) => id === school.data);
  if (!membership?.permissions.includes('admissions.configure')) {
    return { error: fail('You do not have permission to manage admissions forms.') };
  }
  return { school: school.data, token };
}
function responseError(cause: unknown, publication: boolean): FormState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return fail('Check the form details and try again.');
    if (cause.status === 401) return fail('Sign in again before making this change.');
    if (cause.status === 403) return fail('You do not have permission to manage admissions forms.');
    if (cause.status === 404) return fail('The pipeline or form is no longer available in this school.');
    if (cause.status === 409) return publication ? { kind: 'conflict',
      messages: ['Someone changed this form’s publication state. Your change was not saved. Reload before changing it again.'] } :
      fail('This form key is already in use for the school.');
  }
  return publication ? {kind: 'unconfirmed', messages: ['We could not confirm whether the intake changed. Reload its publication state before trying again.']} :
    fail('We could not confirm the change. Reload the forms list before trying again.');
}

export async function saveNewForm(rawSchool: string, fields: unknown): Promise<FormState> {
  try {
    const auth = await authorized(rawSchool);
    if (auth.error) return auth.error;
    const checked = checkManagedForm(fields);
    if (checked.errors) return { kind: 'error', messages: checked.errors };
    const result = await createManagedForm(auth.token, auth.school, checked.value);
    revalidatePath('/workspace/' + auth.school + '/admissions/forms');
    return { kind: 'success', messages: ['Form created. Application intake is closed.'], saved: result };
  } catch (cause) { return responseError(cause, false); }
}

export async function savePublication(rawSchool: string, id: string, enabled: boolean, form: FormData): Promise<FormState> {
  try {
    const auth = await authorized(rawSchool);
    if (auth.error) return auth.error;
    if (!schoolIdSchema.safeParse(id).success) return fail('This form is not available.');
    if (form.get('confirm') !== 'on') return fail('Confirm the publication change before saving.');
    const data = publicationInputSchema.safeParse({ enabled, expectedRevision: form.get('expectedRevision') });
    if (!data.success) return fail('Reload this form before trying again.');
    const saved = await changeFormPublication(auth.token, auth.school, id, data.data);
    revalidatePath('/workspace/' + auth.school + '/admissions/forms');
    return { kind: 'success', messages: [saved.enabled ? 'Application intake opened. Applicants can reach it only if the school website is public.' :
      'Application intake closed. This does not change existing submissions.'], saved };
  } catch (cause) { return responseError(cause, true); }
}
