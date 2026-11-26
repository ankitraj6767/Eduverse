import 'server-only';
import { ApiError, response } from './api';
import { rotatedInvitationSchema, rotateInputSchema } from './platform-invitation-contracts';

export async function rotateOwnerCode(token: string, rawInput: unknown) {
  const { schoolId, email } = rotateInputSchema.parse(rawInput);
  const result = await response('/api/v1/platform/schools/' + schoolId + '/owner-invites/rotate', token, { email }, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  return rotatedInvitationSchema.parse(await result.json());
}
