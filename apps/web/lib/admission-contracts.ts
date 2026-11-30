import { z } from 'zod';
const id = z.uuid();
// Navigation context only. Return paths still perform the normal case authorization.
export const admissionReturnScope = z.strictObject({
  caseId: id,
  caseListAfter: id.optional(),
  revisionAfter: z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER).optional(),
});
const label = z.string().min(1).max(100);
const dateTime = z.iso.datetime({offset: true});
const stageKey = z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
const reference = z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/);
export const outcome = z.enum(['OPEN', 'ADMITTED', 'REJECTED', 'WITHDRAWN']);
export const outcomeLabels: Record<z.infer<typeof outcome>, string> = {
  OPEN: 'In progress', ADMITTED: 'Approved', REJECTED: 'Rejected', WITHDRAWN: 'Withdrawn',
};
export const pipelineSummary = z.object({id, label, createdAt: dateTime});
export const pipelineView = pipelineSummary.extend({
  stages: z.array(z.object({key: stageKey, label, entryPoint: z.boolean(), outcome})).min(2).max(24),
  transitions: z.array(z.object({fromStage: stageKey, toStage: stageKey})).min(1).max(96),
});
export function admissionStageAnchor(key: string) {
  return 'admission-stage-' + stageKey.parse(key);
}
export const intake = z.object({pipelineId: id, reference, applicantName: z.string().trim().min(1).max(160)});
export const admissionCaseSchema = intake.extend({id, stageKey, stageLabel: label, outcome, revision: z.number().int().nonnegative()});
const revision = z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number)
  .refine((number) => Number.isSafeInteger(number) && number >= 0);
export const moveInput = z.object({targetStage: stageKey, expectedRevision: revision});
export const enrollmentInput = z.object({studentNumber: reference, expectedRevision: revision});
export const caseHistory = z.object({
  revision: z.number().int().nonnegative(), previousStage: stageKey.nullable(), nextStage: stageKey, occurredAt: dateTime,
});
export const admissionEnrollment = z.object({caseId: id, studentId: id, studentNumber: reference, enrolledAt: dateTime});
export type AdmissionCaseView = z.infer<typeof admissionCaseSchema>;
