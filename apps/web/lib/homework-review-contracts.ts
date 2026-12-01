import { z } from 'zod';
import { homeworkScopeSchema } from './homework-contracts.ts';

export const SUBMISSIONS_READ = 'academics.submissions.read';
export const SUBMISSIONS_GRADE = 'academics.submissions.grade';
export const REVIEW_PAGE = 20;
export const homeworkReviewScope = homeworkScopeSchema.extend({ homeworkId: z.uuid() });
export const reviewQuerySchema = z.object({
  year: z.uuid(), class: z.uuid(), after: z.uuid().optional(), student: z.uuid().optional(), homeworkAfter: z.uuid().optional(),
});
export type ReviewScope = z.output<typeof homeworkReviewScope>;
const latestRevision = Number.MAX_SAFE_INTEGER;
const revision = z.number().int().min(1).max(latestRevision);
const uint = z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number);
const score = z.number().int().min(0).max(1000);
const maxScore = score.min(1);
const gradedFields = z.object({ score, maxScore, comment: z.string().max(2000) });
const inRange = ({ score, maxScore }: { score: number; maxScore: number }) => score <= maxScore;
export const reviewedSubmissionSchema = z.object({
  studentId: z.uuid(), studentName: z.string().min(1).max(160), answer: z.string().min(1).max(4000),
  revision, submittedAt: z.iso.datetime({ offset: true }),
});
export const homeworkFeedbackSchema = gradedFields.extend({
  submissionRevision: revision, revision, published: z.boolean(), gradedAt: z.iso.datetime({ offset: true }),
}).refine(inRange);
export type HomeworkFeedback = z.output<typeof homeworkFeedbackSchema>;
export const gradeInputSchema = z.object({
  submissionRevision: uint.pipe(revision),
  expectedRevision: uint.pipe(z.number().int().min(0).max(latestRevision - 1)),
  score: uint.pipe(score), maxScore: uint.pipe(maxScore), comment: z.string().trim().max(2000),
}).refine(inRange);
export type GradeInput = z.output<typeof gradeInputSchema>;
export const releaseInputSchema = z.object({
  expectedRevision: uint.pipe(revision.max(latestRevision - 1)),
  published: z.enum(['true', 'false']).transform((value) => value === 'true'),
});
export type ReleaseInput = z.output<typeof releaseInputSchema>;

export function reviewRoute(scope: ReviewScope) {
  return '/workspace/' + scope.schoolId + '/homework/' + scope.homeworkId + '/submissions';
}
export function reviewUrl(scope: ReviewScope, after?: string, student?: string, homeworkAfter?: string) {
  return reviewRoute(scope) + '?' + new URLSearchParams({
    year: scope.yearId, class: scope.classId, ...(after ? { after } : {}), ...(student ? { student } : {}),
    ...(homeworkAfter ? { homeworkAfter } : {}),
  });
}
