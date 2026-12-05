import { z } from 'zod';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT, reportCardDraftSchema, reportCardDraftUrl, type ReportCardScope } from './report-card-draft-contracts.ts';

export const REPORT_CARD_PUBLISH = 'reports.cards.publish';
export const REPORT_CARD_REVIEW_READ = [REPORT_CARD_DRAFT, REPORT_CARD_APPROVE, REPORT_CARD_PUBLISH] as const;
const max = Number.MAX_SAFE_INTEGER;
const reviewVersion = z.number().int().min(0).max(max);
const reportVersion = reviewVersion.min(1);
const inputText = z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number);
const action = z.enum(['APPROVE', 'RELEASE', 'WITHDRAW']);
const status = z.object({
  reviewRevision: reviewVersion,
  // A missing pointer is unknown, not proof that no version is approved or released.
  approvedVersion: reportVersion.nullable(),
  releasedVersion: reportVersion.nullable(),
});
export const reviewedReportSchema = z.object({ review: status, current: reportCardDraftSchema })
  .refine(({ current, review }) => current.version === current.cardRevision &&
    (review.approvedVersion ?? 0) <= current.version && (review.releasedVersion ?? 0) <= current.version);
export const reportReviewInput = z.object({
  action,
  expectedReviewRevision: inputText.pipe(reviewVersion.max(max - 1)),
  version: inputText.pipe(reportVersion),
});
export type ReportReviewAction = z.output<typeof action>;
export type ReportReviewInput = z.output<typeof reportReviewInput>;
export type ReviewedReport = z.output<typeof reviewedReportSchema>;
export type ReviewStatus = z.output<typeof status>;

export const reportReviewUnconfirmedMessage = 'We could not confirm the change. Reload the review status before trying again.';

export function reportReviewReceiptMatches(previous: ReviewedReport, input: ReportReviewInput, received: ReviewedReport) {
  if (received.current.id !== previous.current.id ||
      previous.review.reviewRevision !== input.expectedReviewRevision ||
      received.review.reviewRevision !== input.expectedReviewRevision + 1) return false;
  if (input.action === 'WITHDRAW') {
    // A new private draft may have appeared; withdrawal still targets only
    // the confirmed released version and cannot change an approval pointer.
    return previous.review.releasedVersion === input.version && received.review.releasedVersion === null &&
      received.review.approvedVersion === previous.review.approvedVersion;
  }
  if (previous.current.version !== input.version || received.current.version !== input.version ||
      received.current.templateId !== previous.current.templateId || received.review.approvedVersion !== input.version) return false;
  return input.action === 'APPROVE' ? received.review.releasedVersion === previous.review.releasedVersion :
    previous.review.approvedVersion === input.version && received.review.releasedVersion === input.version;
}

export function availableReviewActions(review: ReviewStatus, currentVersion: number, grants: readonly string[]) {
  if (review.reviewRevision >= max) return [];
  const options: { action: ReportReviewAction; version: number }[] = [];
  if (grants.includes(REPORT_CARD_APPROVE) && review.approvedVersion !== currentVersion)
    options.push({ action: 'APPROVE', version: currentVersion });
  if (grants.includes(REPORT_CARD_PUBLISH)) {
    if (review.approvedVersion === currentVersion && review.releasedVersion !== currentVersion)
      options.push({ action: 'RELEASE', version: currentVersion });
    if (review.releasedVersion !== null) options.push({ action: 'WITHDRAW', version: review.releasedVersion });
  }
  return options;
}

export function reportCardReviewUrl(scope: ReportCardScope) {
  return reportCardDraftUrl(scope) + '/review';
}
