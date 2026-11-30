import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { schoolIdSchema } from './contracts';

export const invitationTokenSchema = z.string().regex(/^[A-Za-z0-9_-]{43}$/);
export const invitationEmailSchema = z.string().trim().max(254).email();
const issuedSchema = z.object({
  id: schoolIdSchema,
  token: invitationTokenSchema,
  expiresAt: z.iso.datetime({ offset: true }),
});

const invitePath = (school: string) => '/api/v1/schools/' + schoolIdSchema.parse(school) + '/member-invites';
export async function issueInvite(access: string, school: string, email: string) {
  return issuedSchema.parse(await (await response(invitePath(school), access, { email }, 'POST')).json());
}
export async function revokeInvite(access: string, school: string, id: string) {
  await response(invitePath(school) + '/' + schoolIdSchema.parse(id), access, undefined, 'DELETE');
}
export async function redeemInvite(access: string, school: string, token: string) {
  const result = await response(invitePath(school) + '/redeem', access, { token }, 'POST');
  // Only the synchronous command response confirms this handoff. Other
  // successful statuses do not establish whether the one-time code was used.
  if (result.status !== 204 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
}
