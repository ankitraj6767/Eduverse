'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError } from '../../../../../lib/api';
import { loadBatchPage, proveAttendanceBatch, writeAttendanceBatch } from '../../../../../lib/attendance-batch-api';
import { attendanceBatchContext, attendanceBatchInput, type AttendanceBatchContext, type AttendanceBatchOutput } from '../../../../../lib/attendance-batch-contracts';
import { appOrigin, sessionToken } from '../../../../../lib/auth';

export type BatchSnapshot = Awaited<ReturnType<typeof loadBatchPage>>;
export type BatchOutcome =
  | { kind: 'idle' }
  | { kind: 'saved'; output: AttendanceBatchOutput; message: string }
  | { kind: 'error' | 'stale' | 'policy' | 'closed' | 'denied' | 'unconfirmed'; message: string };
type BatchReload = { kind: 'loaded'; snapshot: BatchSnapshot } | { kind: 'error'; message: string } | { kind: 'denied'; message: string };

export async function saveAttendanceBatch(context: AttendanceBatchContext, untrusted: unknown, confirmed: boolean): Promise<BatchOutcome> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'denied', message: 'Request not permitted.' };
  const scope = attendanceBatchContext.safeParse(context);
  const body = attendanceBatchInput.safeParse(untrusted);
  if (!scope.success) return { kind: 'denied', message: 'This class or date is not available.' };
  if (!body.success || confirmed !== true) return { kind: 'error', message: 'Choose and confirm 1 to 50 attendance changes.' };
  const token = await sessionToken();
  if (!token) return { kind: 'denied', message: 'Sign in again before saving attendance.' };
  let canRequestCorrection = false;
  try {
    const proof = await proveAttendanceBatch(token, scope.data);
    canRequestCorrection = proof.canRequestCorrection;
    const output = await writeAttendanceBatch(token, scope.data, body.data);
    revalidatePath('/workspace/' + scope.data.schoolId + '/attendance');
    revalidatePath('/workspace/' + scope.data.schoolId + '/my-classes');
    return { kind: 'saved', output, message: output.marks.length === 1 ? 'Saved 1 attendance mark.' : `Saved ${output.marks.length} attendance marks.` };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 409) return { kind: 'stale', message: 'Another editor changed at least one mark. No changes in this batch were saved. Reload current marks to review your selections.' };
      if (cause.status === 422) return { kind: 'policy', message: 'This school requires an approved correction to change recorded attendance. Nothing was saved. ' +
        (canRequestCorrection ? 'Use Attendance corrections for those marks.' : 'Ask an administrator for correction access.') };
      if (cause.status === 423) return { kind: 'closed', message: 'Attendance marking is closed for this day. Nothing was saved.' };
      if (cause.status === 401) return { kind: 'denied', message: 'Sign in again before saving attendance.' };
      if (cause.status === 403 || cause.status === 404) return { kind: 'denied', message: 'This class or one of its roster entries is no longer available for marking. Nothing was saved.' };
      if (cause.status === 400) return { kind: 'error', message: 'Nothing was saved. Check the class date and selected statuses before trying again.' };
    }
    return { kind: 'unconfirmed', message: 'We could not confirm whether the batch saved. Reload current marks before trying again.' };
  }
}

export async function reloadAttendanceBatch(context: AttendanceBatchContext): Promise<BatchReload> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'denied', message: 'Request not permitted.' };
  const scope = attendanceBatchContext.safeParse(context);
  if (!scope.success) return { kind: 'denied', message: 'This class or date is not available.' };
  const token = await sessionToken();
  if (!token) return { kind: 'denied', message: 'Sign in again to continue.' };
  try {
    await proveAttendanceBatch(token, scope.data);
    return { kind: 'loaded', snapshot: await loadBatchPage(token, scope.data) };
  } catch (cause) {
    if (cause instanceof ApiError && [400, 401, 403, 404].includes(cause.status))
      return { kind: 'denied', message: 'This class or date is no longer available for marking.' };
    return { kind: 'error', message: 'We could not reload the roster. Your draft has not been cleared.' };
  }
}
