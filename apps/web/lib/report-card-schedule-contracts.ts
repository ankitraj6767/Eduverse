import { z } from 'zod';
import type { ReportCardScope } from './report-card-draft-contracts.ts';
import { reportCardReviewUrl, type ReviewedReport } from './report-card-review-contracts.ts';

const maximum = Number.MAX_SAFE_INTEGER;
const revision = z.number().int().min(0).max(maximum);
const revisionText = z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number);
const expectedReview = revisionText.pipe(revision.max(maximum - 1));
const expectedSchedule = revisionText.pipe(revision.max(maximum - 1));
const instant = z.union([z.iso.datetime({ offset: true }), z.iso.datetime({ offset: true, precision: -1 })])
  .refine((value) => Number.isFinite(Date.parse(value)));

export const reportScheduleTime = z.string()
  .regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})$/)
  .pipe(z.iso.datetime({ offset: true, precision: -1 }))
  .refine((value) => {
    if (!Number.isFinite(Date.parse(value)) || value.endsWith('-00:00')) return false;
    if (value.endsWith('Z')) return true;
    const hours = Number(value.slice(-5, -3));
    const minutes = Number(value.slice(-2));
    return hours < 18 || (hours === 18 && minutes === 0);
  });
export const scheduleAvailabilitySchema = z.object({ enabled: z.literal(true) });
export const reportScheduleUnconfirmedMessage =
  'We could not confirm the change. Reload the schedule to check its current status before trying again.';

export const reportScheduleSchema = z.object({
  scheduleRevision: revision.min(1), cardVersion: revision.min(1), publishAt: instant,
  state: z.enum(['PENDING', 'CANCELLED', 'RELEASED', 'BLOCKED']), processedAt: instant.nullish().transform((value) => value ?? null),
}).refine(({ state, processedAt }) => (state === 'PENDING') === (processedAt === null));

export const saveReportScheduleInput = z.object({
  publishAt: reportScheduleTime, version: revisionText.pipe(revision.min(1)),
  expectedReviewRevision: expectedReview, expectedScheduleRevision: expectedSchedule,
});
export const cancelReportScheduleInput = z.object({
  expectedScheduleRevision: revisionText.pipe(revision.min(1).max(maximum - 1)),
});
export type ReportSchedule = z.output<typeof reportScheduleSchema>;
export type SaveReportSchedule = z.output<typeof saveReportScheduleInput>;
export type CancelReportSchedule = z.output<typeof cancelReportScheduleInput>;

// The same instant can be serialized with different UTC offsets or precision.
// Date.parse alone would silently discard any fractional precision beyond milliseconds.
export function sameScheduleInstant(first: string, second: string) {
  const fraction = (value: string) => /\.(\d+)/.exec(value)?.[1].replace(/0+$/, '') ?? '';
  return Date.parse(first) === Date.parse(second) && fraction(first) === fraction(second);
}

export function validScheduleWindow(time: string, now: number) {
  const at = Date.parse(time);
  return at > now && at <= now + 365 * 24 * 60 * 60 * 1000;
}
export function approvedForSchedule(report: ReviewedReport) {
  const { current, review } = report;
  return review.reviewRevision < maximum && review.approvedVersion === current.version && review.releasedVersion !== current.version;
}
// This GET context is advisory. The review action still requires exact current authorization and confirmation.
export const manualScheduleReleaseQuery = z.object({
  scheduleVersion: revisionText.pipe(revision.min(1)),
  scheduleReviewRevision: revisionText.pipe(revision),
});
export function manualScheduleReleaseUrl(scope: ReportCardScope, version: number, reviewRevision: number) {
  return reportCardReviewUrl(scope) + '?' + new URLSearchParams({
    scheduleVersion: String(version), scheduleReviewRevision: String(reviewRevision),
  }) + '#report-review-action-title';
}

export function reportScheduleUrl(scope: ReportCardScope) {
  return reportCardReviewUrl(scope) + '/schedule';
}
