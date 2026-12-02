import { z } from 'zod';
import { attendanceDateSchema, attendanceMarkSchema } from './attendance-contracts.ts';

export const CORRECTIONS_REQUEST = 'attendance.corrections.request';
export const CORRECTIONS_DECIDE = 'attendance.corrections.decide';
export const CORRECTION_PAGE = 20;
export const correctionUnconfirmed = () => ({
  kind: 'unconfirmed' as const,
  message: 'We could not confirm the correction change. Reload current attendance before trying again.',
});
const id = z.uuid();
const status = attendanceMarkSchema.shape.status;
const boundedReason = z.string().trim().min(1).max(400).refine((text) => !/[\p{Cc}\p{Cf}]/u.test(text));
const revision = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER - 1);
const revisionText = z.string().regex(/^[1-9][0-9]{0,15}$/).transform(Number).pipe(revision);
const safeName = z.string().trim().min(1).max(160);

export const correctionScope = z.object({ schoolId: id, yearId: id, classId: id, date: attendanceDateSchema });
export const correctionQuery = z.object({
  year: id, class: id, date: attendanceDateSchema,
  after: id.optional(), markAfter: id.optional(), student: id.optional(),
});
export const correctionView = z.object({
  id, studentId: id, studentName: safeName, originalStatus: status, requestedStatus: status, originalRevision: revision,
  state: z.enum(['PENDING', 'APPROVED', 'REJECTED']), revision: z.union([z.literal(0), z.literal(1)]),
  reason: boundedReason, decisionReason: boundedReason.nullish().transform((text) => text ?? null),
  canDecide: z.boolean(),
}).refine((row) => row.originalStatus !== row.requestedStatus &&
  (row.state === 'PENDING' ? row.revision === 0 && row.decisionReason === null :
    row.revision === 1 && row.decisionReason !== null && !row.canDecide));
export const correctionCapabilities = z.object({
  canRequest: z.boolean(), canDecide: z.boolean(), requiresApprovalForExisting: z.boolean(),
  classLabel: z.string().trim().min(1).max(100), section: z.string().trim().min(1).max(80),
  yearLabel: z.string().trim().min(1).max(100),
}).refine(({ canRequest, canDecide }) => canRequest || canDecide);
export const sourceMark = z.object({ studentId: id, studentName: safeName, status, revision: attendanceMarkSchema.shape.revision });
export type SourceMark = z.output<typeof sourceMark>;
export const correctionRequest = z.object({
  studentId: id, requestedStatus: status, expectedMarkRevision: revisionText, reason: boundedReason,
});
export const correctionDecision = z.object({
  expectedRevision: z.literal('0').transform(() => 0 as const),
  decision: z.enum(['APPROVE', 'REJECT']), reason: boundedReason,
});
export type CorrectionScope = z.output<typeof correctionScope>;
export type Correction = z.output<typeof correctionView>;
export type CorrectionRequest = z.output<typeof correctionRequest>;
export type CorrectionDecision = z.output<typeof correctionDecision>;

export function correctionsUrl(scope: CorrectionScope, state: { after?: string; markAfter?: string; student?: string } = {}) {
  return '/workspace/' + scope.schoolId + '/attendance/corrections?' + new URLSearchParams({
    year: scope.yearId, class: scope.classId, date: scope.date,
    ...(state.after ? { after: state.after } : {}), ...(state.markAfter ? { markAfter: state.markAfter } : {}),
    ...(state.student ? { student: state.student } : {}),
  });
}

export const correctionReceiptQuery = correctionQuery.pick({ year: true, class: true, date: true, after: true }).strict();

export function correctionReceiptPath(scope: CorrectionScope, correctionId: string, after?: string) {
  const valid = correctionScope.parse(scope);
  const id = correctionView.shape.id.parse(correctionId).toLowerCase();
  const query = correctionReceiptQuery.parse({ year: valid.yearId, class: valid.classId, date: valid.date, after });
  return '/workspace/' + valid.schoolId + '/attendance/corrections/' + id + '?' + new URLSearchParams({
    year: query.year, class: query.class, date: query.date, ...(query.after ? { after: query.after } : {}),
  });
}

export function correctionExactCursor(rawId: string) {
  const id = correctionView.shape.id.parse(rawId).toLowerCase();
  const value = BigInt('0x' + id.replaceAll('-', ''));
  if (value === 0n) return null;
  // The two native lists use PostgreSQL UUID byte order. The immediate
  // predecessor is a cursor, not a resource ID and need not share its variant.
  const hex = (value - 1n).toString(16).padStart(32, '0');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

export const officialCorrectionMark = attendanceMarkSchema;

export function correctionAppliedMark(correction: Correction, mark: z.output<typeof attendanceMarkSchema> | null) {
  if (correction.state !== 'APPROVED' || !mark || mark.studentId.toLowerCase() !== correction.studentId.toLowerCase())
    return 'unverified';
  const applied = correction.originalRevision + 1;
  if (mark.revision > applied) return 'later';
  return mark.revision === applied && mark.status === correction.requestedStatus ? 'matches' : 'unverified';
}
