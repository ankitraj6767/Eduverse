'use server';

import { headers } from 'next/headers';
import { ApiError } from '../../../lib/api';
import { appOrigin, sessionToken } from '../../../lib/auth';
import { platformAccess, provisionPrivateSchool } from '../../../lib/platform-api';
import { provisionSchoolSchema, type ProvisionedSchool } from '../../../lib/platform-contracts';

export type ProvisionState = { kind: 'idle' | 'error'; message?: string };
type ProvisionResult = ProvisionState | { kind: 'success'; school: ProvisionedSchool };
const fail = (message: string): ProvisionState => ({ kind: 'error', message });

export async function createPrivateSchool(form: FormData): Promise<ProvisionResult> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before creating a school.');
  if (form.get('confirm') !== 'on') return fail('Confirm the school and intended owner before creating it.');
  const input = provisionSchoolSchema.safeParse({
    slug: form.get('slug'), displayName: form.get('displayName'), brandColor: form.get('brandColor'),
    timezone: form.get('timezone'), locale: form.get('locale'), ownerEmail: form.get('ownerEmail'),
  });
  if (!input.success) return fail('Check the school details and enter a valid verified owner email.');
  try {
    await platformAccess(token);
    return { kind: 'success', school: await provisionPrivateSchool(token, input.data) };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return fail('Check the school code, time zone, language tag and owner email.');
      if (cause.status === 401) return fail('Sign in again before creating a school.');
      if (cause.status === 403) return fail('You do not have permission to create a private school.');
      if (cause.status === 409) return fail('This school code is already in use. Choose a different code.');
    }
    return fail('We could not confirm whether the school was created. Check with your platform team before retrying.');
  }
}
