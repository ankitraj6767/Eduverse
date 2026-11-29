import { z } from 'zod';
import { familyHomeworkSchema } from './homework-contracts.ts';

const positiveRevision = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const STUDENT_ANSWER_LIMIT = 4000;
export const UNCONFIRMED_STUDENT_ANSWER = 'We could not confirm the submission. Copy your draft if needed, then reload and check your saved answer before trying again.';

export const ownStudentSchema = z.object({ displayName: z.string().trim().min(1).max(160) });
export const ownHomeworkSchema = familyHomeworkSchema.extend({ submissionRevision: positiveRevision.nullable() });
export const ownHomeworkAnswerSchema = z.object({
  answer: z.string().min(1).max(STUDENT_ANSWER_LIMIT),
  revision: positiveRevision,
  submittedAt: z.iso.datetime({ offset: true }),
});
export const ownHomeworkAnswerInput = z.object({
  answer: z.string().trim().min(1).max(STUDENT_ANSWER_LIMIT),
  expectedRevision: z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export const ownHomeworkQuery = z.object({ after: z.uuid().optional(), work: z.uuid().optional() });

export type OwnHomeworkAnswer = z.output<typeof ownHomeworkAnswerSchema>;
export type OwnHomeworkAnswerInput = z.output<typeof ownHomeworkAnswerInput>;
