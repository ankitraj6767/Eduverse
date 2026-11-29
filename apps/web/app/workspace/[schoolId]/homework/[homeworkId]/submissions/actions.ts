'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../lib/auth';
import { putFeedback, putFeedbackPublication, reviewFeedback } from '../../../../../../lib/homework-review-api';
import {
  gradeInputSchema, homeworkReviewScope, releaseInputSchema, reviewRoute, SUBMISSIONS_GRADE, SUBMISSIONS_READ, type ReviewScope,
} from '../../../../../../lib/homework-review-contracts';
import { schoolIdSchema } from '../../../../../../lib/contracts';

export type ReviewState = { kind: 'idle' | 'success' | 'conflict' | 'error'; message?: string };
const invalid = (message: string): ReviewState => ({ kind: 'error', message });
const stale = (): ReviewState => ({ kind: 'conflict', message: 'The submission or feedback changed. Reload and review the current answer before trying again.' });

async function authorize(value: ReviewScope, rawStudent: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: invalid('Request not permitted.') };
  const scope = homeworkReviewScope.safeParse(value);
  const student = schoolIdSchema.safeParse(rawStudent);
  if (!scope.success || !student.success) return { error: invalid('Choose a valid class submission.') };
  const token = await sessionToken();
  if (!token) return { error: invalid('Sign in again to change homework feedback.') };
  const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
  if (!school || ![SUBMISSIONS_READ, SUBMISSIONS_GRADE].every((key) => school.permissions.includes(key)))
    return { error: invalid('You do not have permission to grade this submission.') };
  // The exact class, homework, student, and both revisions are checked by the API on each mutation.
  return { scope: scope.data, student: student.data, token };
}
function failure(cause: unknown): ReviewState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return invalid('Enter a whole-number score up to the maximum score.');
    if (cause.status === 401) return invalid('Sign in again to change homework feedback.');
    if (cause.status === 403) return invalid('You do not have permission to grade this submission.');
    if (cause.status === 404) return invalid('The submission or feedback is not available in this class.');
    if (cause.status === 409) return stale();
  }
  return invalid('The change could not be confirmed. Reload the submission before trying again.');
}

export async function saveReviewGrade(scope: ReviewScope, student: string, form: FormData): Promise<ReviewState> {
  try {
    const auth = await authorize(scope, student);
    if (auth.error) return auth.error;
    const body = gradeInputSchema.safeParse(Object.fromEntries(
      ['submissionRevision', 'expectedRevision', 'score', 'maxScore', 'comment'].map((key) => [key, form.get(key)]),
    ));
    if (!body.success) return invalid('Enter a whole-number score up to the maximum (1–1,000) and an optional comment of at most 2,000 characters.');
    const prior = await reviewFeedback(auth.token, auth.scope, auth.student);
    if ((prior?.revision ?? 0) !== body.data.expectedRevision) return stale();
    if (prior?.published && form.get('confirmWithdrawal') !== 'on')
      return invalid('Confirm that saving a new draft withdraws the released feedback.');
    await putFeedback(auth.token, auth.scope, auth.student, body.data);
    revalidatePath(reviewRoute(auth.scope));
    revalidatePath('/workspace/' + auth.scope.schoolId + '/student');
    return { kind: 'success', message: 'Feedback saved as a draft. The student cannot see it until you release it.' };
  } catch (cause) { return failure(cause); }
}
export async function changeReviewRelease(scope: ReviewScope, student: string, form: FormData): Promise<ReviewState> {
  try {
    const auth = await authorize(scope, student);
    if (auth.error) return auth.error;
    if (form.get('confirm') !== 'on') return invalid('Confirm the feedback visibility change.');
    const body = releaseInputSchema.safeParse({ published: form.get('published'), expectedRevision: form.get('expectedRevision') });
    if (!body.success) return invalid('Reload the feedback before changing its visibility.');
    const prior = await reviewFeedback(auth.token, auth.scope, auth.student);
    if (!prior) return invalid('The submission or feedback is not available in this class.');
    if (prior.revision !== body.data.expectedRevision) return stale();
    await putFeedbackPublication(auth.token, auth.scope, auth.student, body.data, prior);
    revalidatePath(reviewRoute(auth.scope));
    revalidatePath('/workspace/' + auth.scope.schoolId + '/student');
    return { kind: 'success', message: body.data.published ?
      'Feedback released to this student. No notification was sent.' : 'Feedback withdrawn from the student portal.' };
  } catch (cause) { return failure(cause); }
}
