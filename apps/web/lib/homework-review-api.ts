import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {
  homeworkFeedbackSchema, homeworkReviewScope, REVIEW_PAGE, reviewedSubmissionSchema,
  type GradeInput, type ReleaseInput, type ReviewScope,
} from './homework-review-contracts';

function submissionsPath(scope: ReviewScope) {
  const { schoolId, yearId, classId, homeworkId } = homeworkReviewScope.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/classes/' + classId +
    '/homework/' + homeworkId + '/submissions';
}
const feedbackPath = (scope: ReviewScope, student: string) => submissionsPath(scope) + '/' + z.uuid().parse(student) + '/feedback';

export async function reviewSubmissions(token: string, scope: ReviewScope, after?: string) {
  const query = new URLSearchParams({ limit: String(REVIEW_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  return z.array(reviewedSubmissionSchema).max(REVIEW_PAGE + 1).parse(
    await (await response(submissionsPath(scope) + '?' + query, token)).json(),
  );
}
export async function reviewFeedback(token: string, scope: ReviewScope, student: string) {
  try { return homeworkFeedbackSchema.parse(await (await response(feedbackPath(scope, student), token)).json()); }
  catch (cause) { if (cause instanceof ApiError && cause.status === 404) return null; throw cause; }
}
export async function putFeedback(token: string, scope: ReviewScope, student: string, body: GradeInput) {
  const current = homeworkFeedbackSchema.parse(await (await response(feedbackPath(scope, student), token, body, 'PUT')).json());
  if (current.published || current.submissionRevision !== body.submissionRevision || current.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected draft feedback revision');
  return current;
}
export async function putFeedbackPublication(token: string, scope: ReviewScope, student: string, body: ReleaseInput) {
  const current = homeworkFeedbackSchema.parse(await (await response(feedbackPath(scope, student) + '/publication', token, body, 'PUT')).json());
  if (current.published !== body.published || current.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected published feedback revision');
  return current;
}
