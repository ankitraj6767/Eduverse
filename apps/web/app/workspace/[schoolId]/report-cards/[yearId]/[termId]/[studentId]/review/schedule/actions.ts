'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../../../../lib/auth';
import { reportCardScopeSchema } from '../../../../../../../../../lib/report-card-draft-contracts';
import { reviewedReport } from '../../../../../../../../../lib/report-card-review-api';
import { REPORT_CARD_PUBLISH } from '../../../../../../../../../lib/report-card-review-contracts';
import { cancelReportSchedule, reportSchedule, reportScheduleAvailable, scheduleReportRelease } from '../../../../../../../../../lib/report-card-schedule-api';
import { approvedForSchedule, cancelReportScheduleInput, reportScheduleUrl, sameScheduleInstant, saveReportScheduleInput, validScheduleWindow } from '../../../../../../../../../lib/report-card-schedule-contracts';

export type ScheduleSaveState = { kind: 'idle' | 'error' | 'conflict' | 'success' | 'unconfirmed'; message?: string };

export async function changeReleaseSchedule(rawScope: unknown, form: FormData): Promise<ScheduleSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const scope = reportCardScopeSchema.safeParse(rawScope);
  if (!scope.success || form.get('confirm') !== 'on') return { kind: 'error', message: 'Confirm the selected schedule action.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before changing the schedule.' };
  const intent = form.get('intent');
  if (intent !== 'save' && intent !== 'cancel') return { kind: 'error', message: 'This schedule action is invalid.' };
  const denied: ScheduleSaveState = { kind: 'error', message: 'Release scheduling is unavailable for this report card.' };
  const stale: ScheduleSaveState = { kind: 'conflict', message: 'The draft, review, or schedule changed. Nothing was changed. Reload before trying again.' };
  const invalidTime: ScheduleSaveState = { kind: 'error', message: 'Enter a date and time with an explicit UTC offset, more than now and at most 365 days ahead.' };
  const fields = {
    publishAt: form.get('publishAt'), version: form.get('version'), expectedReviewRevision: form.get('expectedReviewRevision'),
    expectedScheduleRevision: form.get('expectedScheduleRevision'),
  };

  let writeStarted = false;
  try {
    const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
    if (!school?.permissions.includes(REPORT_CARD_PUBLISH) || !await reportScheduleAvailable(token, scope.data)) return denied;
    const current = await reportSchedule(token, scope.data);
    if (intent === 'cancel') {
      const input = cancelReportScheduleInput.safeParse(fields);
      if (!input.success || !current || current.state !== 'PENDING' ||
          current.scheduleRevision !== input.data.expectedScheduleRevision) return stale;
      writeStarted = true;
      const cancelled = await cancelReportSchedule(token, scope.data, input.data);
      if (cancelled.cardVersion !== current.cardVersion || !sameScheduleInstant(cancelled.publishAt, current.publishAt)) {
        throw new Error('Unexpected cancelled schedule target');
      }
    } else {
      const input = saveReportScheduleInput.safeParse(fields);
      if (!input.success || !validScheduleWindow(input.data.publishAt, Date.now())) return invalidTime;
      const reviewed = await reviewedReport(token, scope.data);
      if (!approvedForSchedule(reviewed) || reviewed.current.version !== input.data.version ||
          reviewed.review.reviewRevision !== input.data.expectedReviewRevision ||
          (current?.scheduleRevision ?? 0) !== input.data.expectedScheduleRevision) return stale;
      writeStarted = true;
      await scheduleReportRelease(token, scope.data, input.data);
    }
    revalidatePath(reportScheduleUrl(scope.data));
    return { kind: 'success', message: intent === 'cancel'
      ? 'Pending release cancelled. Any previously released version is unchanged.'
      : 'Release scheduled for the exact approved version. It will be checked again before release. No notifications were sent.' };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 409) return stale;
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before changing the schedule.' };
      if (error.status === 403 || error.status === 404) return denied;
      if (error.status === 400) return intent === 'save'
        ? invalidTime : { kind: 'error', message: 'This schedule action is invalid.' };
    }
    return writeStarted
      ? { kind: 'unconfirmed', message: 'We could not confirm the change. Reload the schedule to check its current status before trying again.' }
      : { kind: 'error', message: 'The current schedule could not be checked. No change was submitted.' };
  }
}
