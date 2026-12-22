'use server';

import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { claimLegacyOwnerRotation,ownerRotationBlocked,finishLegacyOwnerRotation } from '../../../../lib/reviewed-owner-rotation-ticket';
import { platformAccess } from '../../../../lib/platform-api';
import { rotateOwnerCode } from '../../../../lib/platform-invitation-api';
import { rotateInputSchema, type RotatedInvitation } from '../../../../lib/platform-invitation-contracts';

export type RotateState = { kind: 'idle' | 'error'; message?: string };
type RotateResult = RotateState | { kind: 'success'; invitation: RotatedInvitation; schoolId:string };
const failure = (message: string): RotateState => ({ kind: 'error', message });

export async function replacePendingOwnerCode(form: FormData): Promise<RotateResult> {
  if ((await headers()).get('origin') !== appOrigin()) return failure('Request not permitted.');
  const token = await sessionToken();
  if (!token) return failure('Sign in again before replacing an owner code.');
  const fields = rotateInputSchema.safeParse({ schoolId: form.get('schoolId'), email: form.get('email') });
  if (!fields.success) return failure('Enter a valid school ID and verified owner email.');
  if (form.get('confirm') !== 'on') return failure('Confirm that any earlier unused owner code will be invalidated.');
  let claim:ReturnType<typeof claimLegacyOwnerRotation>=null;
  try {
    if(ownerRotationBlocked(token,fields.data.schoolId))return failure('An exact owner rotation is unresolved. Check the recorded operation before another rotation.');
    if(!(await platformAccess(token)).canProvision||await sessionToken()!==token)return failure('You do not have permission to replace an owner code.');
    claim=claimLegacyOwnerRotation(token,fields.data.schoolId);
    if(!claim)return failure('An exact owner rotation is unresolved. Check the recorded operation before another rotation.');
    return { kind: 'success', invitation: await rotateOwnerCode(token, fields.data), schoolId:fields.data.schoolId.toLowerCase() };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return failure('Check the school ID and verified owner email.');
      if (cause.status === 401) return failure('Sign in again before replacing an owner code.');
      if (cause.status === 403) return failure('You do not have permission to replace an owner code.');
      if (cause.status === 404) return failure('This school could not be found. Check the school ID.');
      if (cause.status === 409) return failure('This school’s initial owner invitation has already been claimed. No owner was replaced.');
    }
    return failure('We could not confirm whether the code was replaced. Check with the platform team before retrying.');
  }finally{if(claim)finishLegacyOwnerRotation(claim);}
}
