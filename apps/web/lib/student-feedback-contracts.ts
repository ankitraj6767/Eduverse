import { z } from 'zod';
import { homeworkFeedbackSchema } from './homework-review-contracts.ts';

const exactRevision = z.string().regex(/^[1-9]\d{0,15}$/).transform(Number)
  .pipe(z.number().int().min(1).max(Number.MAX_SAFE_INTEGER));
export const studentFeedbackQuery = z.strictObject({
  after: z.uuid().optional(), assignment: z.string().regex(/^[a-f0-9]{64}$/), revision: exactRevision,
});

export function studentFeedbackRoute(base: string, work: string, assignment: string, revision: number, after?: string) {
  return base + '/' + work + '/feedback?' + new URLSearchParams({
    assignment, revision: String(revision), ...(after ? { after } : {}),
  });
}
// The two read-only destinations bind the same selected assignment and saved revision.
export const studentSubmissionReceiptQuery = studentFeedbackQuery;
export function studentSubmissionReceiptRoute(base: string, work: string, assignment: string, revision: number, after?: string) {
  return base + '/' + work + '/submission-receipt?' + new URLSearchParams({
    assignment, revision: String(revision), ...(after ? { after } : {}),
  });
}

export function classifyReleasedStudentFeedback(input: unknown, expectedRevision: number) {
  const checked = homeworkFeedbackSchema.parse(input);
  if (!checked.published || checked.submissionRevision < expectedRevision) return { kind: 'absent' as const };
  if (checked.submissionRevision > expectedRevision) return { kind: 'changed' as const };
  return { kind: 'released' as const,
    feedback: { score: checked.score, maxScore: checked.maxScore, comment: checked.comment } };
}
