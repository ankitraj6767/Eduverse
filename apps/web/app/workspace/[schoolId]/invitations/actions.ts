'use server';

import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { invitationEmailSchema, issueInvite, revokeInvite } from '../../../../lib/invitations';

export type InviteState = {
  kind: 'idle' | 'error' | 'issued' | 'revoked';
  message?: string;
  invitation?: { id: string; token: string; expiresAt: string };
};

export async function changeInvitation(school: string, operation: 'issue' | 'revoke', _previous: InviteState, form: FormData): Promise<InviteState> {
  if ((await headers()).get('origin') !== appOrigin() || !schoolIdSchema.safeParse(school).success)
    return { kind: 'error', message: 'Request not allowed.' };
  const access = await sessionToken();
  if (!access) return { kind: 'error', message: 'Sign in again to manage invitations.' };

  try {
    if (operation === 'issue') {
      const email = invitationEmailSchema.safeParse(form.get('email'));
      if (!email.success) return { kind: 'error', message: 'Enter a valid email address.' };
      return { kind: 'issued', invitation: await issueInvite(access, school, email.data), message: 'Invitation created. Save the code before leaving this page.' };
    }
    if (operation !== 'revoke') return { kind: 'error', message: 'Request not allowed.' };
    const id = schoolIdSchema.safeParse(String(form.get('inviteId') ?? '').trim());
    if (!id.success) return { kind: 'error', message: 'Enter the invitation ID.' };
    await revokeInvite(access, school, id.data);
    return { kind: 'revoked', message: 'Invitation revoked.' };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again to manage invitations.' };
      if (error.status === 403) return { kind: 'error', message: 'You don’t have permission to manage invitations.' };
      if (error.status === 404) return { kind: 'error', message: 'This invitation is no longer pending for this school.' };
    }
    return { kind: 'error', message: 'Invitations are unavailable right now. Try again later.' };
  }
}
