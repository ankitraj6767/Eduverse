'use server';

import { headers } from 'next/headers';
import { redirect } from 'next/navigation';
import { ApiError } from '../../lib/api';
import { appOrigin, sessionToken } from '../../lib/auth';
import { schoolIdSchema } from '../../lib/contracts';
import {joinSchoolId} from '../../lib/invitation-join-contracts';
import { invitationTokenSchema, redeemInvite } from '../../lib/invitations';

export type JoinState = { kind: 'ready'; message: string } | { kind: 'unconfirmed'; message: string; schoolId: string };
const ready = (message: string): JoinState => ({ kind: 'ready', message });
const unconfirmed = (schoolId: string): JoinState => ({
  kind: 'unconfirmed', schoolId,
  message: 'We could not confirm whether the invitation was used. Check your access in this school before using the code again.',
});

export async function joinSchool(selectedSchool:string|undefined, previous: JoinState, form: FormData): Promise<JoinState> {
  if ((await headers()).get('origin') !== appOrigin()) return ready('Request not allowed.');
  const reviewed=joinSchoolId.optional().safeParse(selectedSchool);
  if(!reviewed.success)return ready('Check the school ID and invitation code.');
  if (previous?.kind === 'unconfirmed') {
    // This UI lock grants no authority. Do not echo client-submitted text or
    // pass through a client URL, even for the read-only recovery link.
    const held = joinSchoolId.safeParse(previous.schoolId);
    return held.success&&(!reviewed.data||reviewed.data===held.data) ? unconfirmed(held.data) : ready('Check the school ID and invitation code.');
  }
  const school = schoolIdSchema.safeParse(String(form.get('school') ?? '').trim().toLowerCase());
  if(reviewed.data&&school.data!==reviewed.data)
    return ready('This link is for a different school. Reopen the link for the exact school or enter its School ID manually.');
  const token = invitationTokenSchema.safeParse(String(form.get('token') ?? '').trim());
  if (!school.success || !token.success) return ready('Check the school ID and invitation code.');
  const access = await sessionToken();
  if (!access) return ready('Sign in again before using this invitation.');
  try {
    await redeemInvite(access, school.data, token.data);
  } catch (error) {
    if (error instanceof ApiError && error.status === 401)
      return ready('Sign in again before using this invitation.');
    if (error instanceof ApiError && error.status === 403)
      return ready('Use the verified email your school invited, or contact your school administrator.');
    if (error instanceof ApiError && error.status === 404)
      return ready('This invitation can’t be used. Verify the school and account or ask for a new invitation.');
    return unconfirmed(school.data);
  }
  redirect('/workspace?' + new URLSearchParams({ joined: school.data }));
}
