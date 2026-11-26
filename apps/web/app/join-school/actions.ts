'use server';

import { headers } from 'next/headers';
import { redirect } from 'next/navigation';
import { ApiError } from '../../lib/api';
import { appOrigin, sessionToken } from '../../lib/auth';
import { schoolIdSchema } from '../../lib/contracts';
import { invitationTokenSchema, redeemInvite } from '../../lib/invitations';

export type JoinState = { message: string };
export async function joinSchool(_previous: JoinState, form: FormData): Promise<JoinState> {
  if ((await headers()).get('origin') !== appOrigin()) return { message: 'Request not allowed.' };
  const school = schoolIdSchema.safeParse(String(form.get('school') ?? '').trim());
  const token = invitationTokenSchema.safeParse(String(form.get('token') ?? '').trim());
  if (!school.success || !token.success) return { message: 'Check the school ID and invitation code.' };
  const access = await sessionToken();
  if (!access) return { message: 'Sign in again before using this invitation.' };
  try {
    await redeemInvite(access, school.data, token.data);
  } catch (error) {
    if (error instanceof ApiError && error.status === 401)
      return { message: 'Sign in again before using this invitation.' };
    if (error instanceof ApiError && error.status === 403)
      return { message: 'Use the verified email your school invited, or contact your school administrator.' };
    if (error instanceof ApiError && error.status === 404)
      return { message: 'This invitation can’t be used. Verify the school and account or ask for a new invitation.' };
    return { message: 'The invitation could not be checked right now. Try again later.' };
  }
  redirect('/workspace?joined=1');
}
