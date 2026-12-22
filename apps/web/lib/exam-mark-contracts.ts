import { z } from 'zod';
import { examStateSchema } from './exam-contracts.ts';

export const MARKS_ENTER = 'exams.marks.enter';
export const MARKS_APPROVE = 'exams.marks.approve';
export const MARKS_PUBLISH = 'exams.marks.publish';
export const MARK_GRANTS = [MARKS_ENTER, MARKS_APPROVE, MARKS_PUBLISH] as const;
export const MARK_PAGE = 25;
export const unconfirmedMarkPolicy = () => ({
  kind: 'unconfirmed' as const,
  message: 'We could not confirm whether the permanent maximum was set. Reload the current marks and check the exam policy before trying again.',
});
export const unconfirmedMarkRecording = () => ({
  kind: 'unconfirmed' as const,
  message: 'We could not confirm whether the private mark was saved. Reload the current mark and check the version before trying again.',
});
export const unconfirmedMarkTransition = () => ({
  kind: 'unconfirmed' as const,
  message: 'We could not confirm the mark action. Reload the current mark before trying again.',
});
const id = z.uuid();
const allRevisions = Number.MAX_SAFE_INTEGER;
const version = z.number().int().min(1).max(allRevisions);
const revisionText = z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number);
const revisionWrite = revisionText.pipe(z.number().int().min(0).max(allRevisions - 1));
const pointPattern = /^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$/;
const points = z.number().min(0).max(999999.99).refine((value) => Number(value.toFixed(2)) === value);
const maximumPoints = points.refine((value) => value >= 0.01);
const parsedPoints = z.string().regex(pointPattern).transform(Number).pipe(points);
export const policySchema = z.object({ maximumPoints, gradingScaleId: id.nullish() });
export const markPolicyInput = z.object({ maximumPoints: parsedPoints.pipe(maximumPoints), gradingScaleId: id.nullable().default(null) });
const status = z.enum(['SCORED', 'ABSENT', 'EXEMPT']);
export const markStateSchema = z.enum(['APPROVE', 'RELEASE', 'WITHDRAW']);
const consistentPoints = (row: { status: z.output<typeof status>; points: number | null }) =>
  (row.status === 'SCORED') === (row.points !== null);
export const markSessionSchema = z.object({
  id, title: z.string().min(1).max(140), examOn: z.iso.date(), classLabel: z.string().min(1).max(100),
  section: z.string().min(1).max(80), subjectLabel: z.string().min(1).max(100), state: examStateSchema,
  maximumPoints: maximumPoints.nullable(),
});
export const markRosterRowSchema = z.object({ studentId: id, studentName: z.string().min(1).max(160) });
export const staffMarkSchema = z.object({
  revision: version, version, approvedVersion: version.nullable(), releasedVersion: version.nullable(),
  status, points: points.nullable(), maximumPoints,
}).refine((value) => consistentPoints(value) && (value.points === null || value.points <= value.maximumPoints) &&
  value.version <= value.revision && (value.approvedVersion === null || value.approvedVersion === value.version) &&
  (value.releasedVersion === null || value.releasedVersion <= value.version));
export const markInputSchema = z.object({
  status, points: z.union([parsedPoints, z.literal('').transform(() => null), z.null()]), expectedRevision: revisionWrite,
}).refine(consistentPoints);
export const markTransitionInput = z.object({
  action: markStateSchema, expectedRevision: revisionWrite.pipe(version), version: revisionText.pipe(version),
});
export const markRosterModeSchema=z.enum(['first','recorded']);
export type MarkRosterMode=z.output<typeof markRosterModeSchema>;
export const markRosterSelectionSchema=z.strictObject({mode:markRosterModeSchema,sessionAfter:id.optional(),after:id.optional()});
export type MarkRosterSelection=z.output<typeof markRosterSelectionSchema>;
export const markRosterCapabilitySchema=z.strictObject({schoolId:id,examId:id,mode:z.enum(['LEGACY','SPLIT']),firstAvailable:z.boolean(),recordedAvailable:z.boolean()})
  .refine(value=>value.mode==='LEGACY'? !value.firstAvailable&&!value.recordedAvailable:value.recordedAvailable);
export const markQuery = z.object({
  exam: id.optional(), sessionAfter: id.optional(), after: id.optional(), student: id.optional(), rosterMode:markRosterModeSchema.optional(),
  pickScale: z.literal('1').optional(), scaleAfter: id.optional(), scale: id.optional(),
}).refine((query) => {
  const scaleIntent = Boolean(query.pickScale || query.scaleAfter || query.scale);
  return (!(query.after || query.student || query.rosterMode || scaleIntent) || !!query.exam) &&
    (!scaleIntent || (!query.student && !query.after && !query.rosterMode)) &&
    (!query.scaleAfter || !!query.pickScale) &&
    (!query.pickScale || !query.scale);
});
export type MarkSession = z.output<typeof markSessionSchema>;
export type StaffMark = z.output<typeof staffMarkSchema>;
export type MarkInput = z.output<typeof markInputSchema>;
export type MarkTransition = z.output<typeof markTransitionInput>;
export type MarkViewQuery = z.output<typeof markQuery>;

export function adjacentMarkRosterStudents(roster: readonly { studentId: string }[], selected: string) {
  const visible = roster.slice(0, MARK_PAGE);
  const index = visible.findIndex(({ studentId }) => studentId === selected);
  if (index < 0) return {};
  return { previous: visible[index - 1]?.studentId, next: visible[index + 1]?.studentId };
}

export const examMarksUrl = (school: string, query: MarkViewQuery = {}) => {
  const params = Object.entries(query).filter((entry): entry is [string, string] => !!entry[1]);
  return '/workspace/' + school + '/exam-marks' + (params.length ? '?' + new URLSearchParams(params) : '');
};
