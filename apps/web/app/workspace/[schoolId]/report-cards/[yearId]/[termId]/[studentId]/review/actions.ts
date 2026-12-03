'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../../../../../lib/auth';
import { REPORT_CARD_APPROVE, reportCardScopeSchema } from '../../../../../../../../lib/report-card-draft-contracts';
import { reportReleaseCheckPath, sealReportReleaseCheck } from '../../../../../../../../lib/report-card-release-check';
import { changeReportReview, reviewedReport } from '../../../../../../../../lib/report-card-review-api';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportCardReviewUrl, reportReviewInput, reportReviewUnconfirmedMessage, type ReviewedReport } from '../../../../../../../../lib/report-card-review-contracts';

export type ReviewSaveState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'outdated' | 'unconfirmed'; message?: string; releaseCheck?: string };

export async function saveReportReview(rawScope: unknown, form: FormData): Promise<ReviewSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const scope = reportCardScopeSchema.safeParse(rawScope);
  const input = reportReviewInput.safeParse({
    action: form.get('reviewAction'), expectedReviewRevision: form.get('expectedReviewRevision'), version: form.get('version'),
  });
  if (!scope.success || !input.success || form.get('confirm') !== 'on')
    return { kind: 'error', message: 'Select and confirm an available action for this exact report-card version.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before changing this report card.' };
  const rule = input.data.action === 'APPROVE' ? REPORT_CARD_APPROVE : REPORT_CARD_PUBLISH;
  const conflict: ReviewSaveState = { kind: 'conflict', message: 'This report card or its review status changed. Nothing was changed. Reload and review the latest version before trying again.' };
  const denied: ReviewSaveState = { kind: 'error', message: 'You cannot perform this action for this report card.' };
  let attempted = false;
  let releaseBasis: ReviewedReport | undefined;
  try {
    const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
    if (!school?.permissions.includes(rule)) return denied;
    const previous = await reviewedReport(token, scope.data);
    if (previous.review.reviewRevision !== input.data.expectedReviewRevision ||
        !availableReviewActions(previous.review, previous.current.version, school.permissions)
          .some(({ action, version }) => action === input.data.action && version === input.data.version)) return conflict;
    try {
      if (input.data.action === 'RELEASE') releaseBasis = previous;
      attempted = true;
      await changeReportReview(token, scope.data, input.data, previous);
    } catch (error) {
      if (!(error instanceof ApiError && error.status === 409)) throw error;
      const rejected: ReviewSaveState = { kind: 'conflict', message: 'No change was made. Reload the current report review before trying again.' };
      if (input.data.action === 'WITHDRAW') return rejected;
      // The 409 already refused the write; this read can only refine the advice.
      const latest = await reviewedReport(token, scope.data).catch(() => null);
      if (!latest || latest.current.id !== previous.current.id || latest.current.templateId !== previous.current.templateId ||
          latest.current.version !== previous.current.version || latest.review.reviewRevision !== previous.review.reviewRevision ||
          latest.review.approvedVersion !== previous.review.approvedVersion ||
          latest.review.releasedVersion !== previous.review.releasedVersion) return rejected;
      return { kind: 'outdated', message: 'School records used by this draft changed or are unavailable. Save a fresh private draft before approving or releasing. No change was made.' };
    }
    revalidatePath(reportCardReviewUrl(scope.data));
    const state = input.data.action === 'APPROVE' ? 'approved. It has not been released by this action.' :
      input.data.action === 'RELEASE' ? 'released for verified students and linked guardians.' : 'withdrawn from student and guardian access.';
    return { kind: 'success', message: 'Version ' + input.data.version + ' ' + state + ' No notifications were sent.' };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before changing this report card.' };
      if (error.status === 403 || error.status === 404) return denied;
      if (error.status === 400) return { kind: 'error', message: 'This report card action is invalid.' };
    }
    if (attempted && releaseBasis && (!(error instanceof ApiError) || error.status >= 500)) {
      try {
        const selection = await sealReportReleaseCheck(key(), token, scope.data, releaseBasis);
        return { kind: 'unconfirmed', message: reportReviewUnconfirmedMessage,
          releaseCheck: reportReleaseCheckPath(scope.data, selection) };
      } catch {
        // The existing general exact reload remains available without a ticket.
      }
    }
    return attempted ? { kind: 'unconfirmed', message: reportReviewUnconfirmedMessage } :
      { kind: 'error', message: 'The current report review could not be checked. Try again.' };
  }
}
