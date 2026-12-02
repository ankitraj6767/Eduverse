'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { proposeCorrection, decideCorrection } from '../../../../../lib/attendance-correction-api';
import {
  CORRECTIONS_DECIDE, CORRECTIONS_REQUEST, correctionDecision, correctionRequest, correctionScope, correctionUnconfirmed, correctionReceiptPath, type CorrectionScope,
} from '../../../../../lib/attendance-correction-contracts';

export type CorrectionReply = { kind: 'idle' | 'error' | 'conflict' | 'unconfirmed' | 'success'; message?: string; receiptPath?: string };
const invalid = (message: string): CorrectionReply => ({ kind: 'error', message });
async function authorize(rawScope: CorrectionScope, required: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: invalid('Request not permitted.') };
  const scope = correctionScope.safeParse(rawScope);
  if (!scope.success) return { error: invalid('Choose a valid class and attendance date.') };
  const token = await sessionToken();
  if (!token) return { error: invalid('Sign in again before making this change.') };
  const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
  if (!school?.permissions.includes(required)) return { error: invalid('You do not have permission to make this correction change.') };
  // The API validates exact class authority, the day, the existing mark and the actor’s distinct decision scope.
  return { token, scope: scope.data };
}
function failure(cause: unknown, attempted: boolean): CorrectionReply {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return invalid('Check the attendance date, status and plain-text reason.');
    if (cause.status === 401) return invalid('Sign in again before making this change.');
    if (cause.status === 403) return invalid('You cannot make this change. A different authorized staff member must decide a request.');
    if (cause.status === 404) return invalid('The linked class, existing mark or correction is no longer available.');
    if (cause.status === 409) return { kind: 'conflict', message: 'The mark or request changed, or a pending request already exists. Reload and review the latest record.' };
  }
  return attempted ? correctionUnconfirmed() : invalid('The current correction could not be checked. Try again.');
}
function refresh(scope: CorrectionScope) {
  const root = '/workspace/' + scope.schoolId;
  revalidatePath(root + '/attendance/corrections');
  revalidatePath(root + '/attendance');
  revalidatePath(root + '/my-classes');
}
export async function submitCorrection(scope: CorrectionScope, studentId: string, expectedMarkRevision: number, form: FormData): Promise<CorrectionReply> {
  let attempted = false;
  try {
    const auth = await authorize(scope, CORRECTIONS_REQUEST);
    if (auth.error) return auth.error;
    const value = correctionRequest.safeParse({
      studentId, expectedMarkRevision: String(expectedMarkRevision), requestedStatus: form.get('requestedStatus'), reason: form.get('reason'),
    });
    if (!value.success) return invalid('Choose a different status and enter a plain-text reason of up to 400 characters.');
    attempted = true;
    const saved = await proposeCorrection(auth.token, auth.scope, value.data);
    refresh(auth.scope);
    return { kind: 'success', message: 'Correction requested. The official attendance mark did not change.', receiptPath: correctionReceiptPath(auth.scope, saved.id) };
  } catch (cause) { return failure(cause, attempted); }
}
export async function resolveCorrection(scope: CorrectionScope, rawId: string, expectedRevision: number, form: FormData): Promise<CorrectionReply> {
  let attempted = false;
  try {
    const auth = await authorize(scope, CORRECTIONS_DECIDE);
    if (auth.error) return auth.error;
    const id = schoolIdSchema.safeParse(rawId);
    const value = correctionDecision.safeParse({
      expectedRevision: String(expectedRevision), decision: form.get('decision'), reason: form.get('reason'),
    });
    if (!id.success || !value.success || form.get('confirm') !== 'on')
      return invalid('Review the proposed change, enter a plain-text decision reason, and confirm.');
    attempted = true;
    await decideCorrection(auth.token, auth.scope, id.data, value.data);
    refresh(auth.scope);
    return { kind: 'success', message: value.data.decision === 'APPROVE' ?
      'Correction approved and applied to the official attendance mark.' : 'Correction rejected. The official attendance mark did not change.' };
  } catch (cause) { return failure(cause, attempted); }
}
