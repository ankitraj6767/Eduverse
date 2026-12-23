import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { schoolIdSchema } from './contracts';
import { ordinaryInviteId, readIssuedInvitation, requireOrdinaryRevocation } from './ordinary-invitation-wire';

export const invitationTokenSchema = z.string().regex(/^[A-Za-z0-9_-]{43}$/);
export const invitationEmailSchema = z.string().trim().max(254).email();
const invitePath = (school: string) => '/api/v1/schools/' + schoolIdSchema.parse(school) + '/member-invites';
export async function issueInvite(access: string, school: string, email: string) {
  return readIssuedInvitation(await response(invitePath(ordinaryInviteId.parse(school)), access, { email }, 'POST'));
}
export async function revokeInvite(access: string, school: string, id: string) {
  await requireOrdinaryRevocation(await response(invitePath(ordinaryInviteId.parse(school)) + '/' + ordinaryInviteId.parse(id), access, undefined, 'DELETE'));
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
