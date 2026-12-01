'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { saveOwnHomeworkAnswer } from '../../../../lib/student-homework-api';
import { ownHomeworkAnswerInput, UNCONFIRMED_STUDENT_ANSWER, type OwnHomeworkAnswer } from '../../../../lib/student-homework-contracts';

export type AnswerState = { kind: 'idle' | 'error' | 'conflict' | 'closed' | 'unavailable' | 'unconfirmed' | 'success'; message?: string; saved?: OwnHomeworkAnswer };

export async function submitAnswer(rawSchool: string, rawWork: string, form: FormData): Promise<AnswerState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const school = schoolIdSchema.safeParse(rawSchool);
  const work = schoolIdSchema.safeParse(rawWork);
  if (!school.success || !work.success) return { kind: 'error', message: 'This assignment is unavailable.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before submitting your answer.' };
  const input = ownHomeworkAnswerInput.safeParse({ answer: form.get('answer'), expectedRevision: form.get('expectedRevision') });
  if (!input.success) return { kind: 'error', message: 'Write a plain-text answer of 1 to 4,000 characters.' };
  try {
    // The API checks the currently verified student, exact placement, published work and deadline on every write.
    const saved = await saveOwnHomeworkAnswer(token, school.data, work.data, input.data);
    revalidatePath('/workspace/' + school.data + '/student');
    return { kind: 'success', message: 'Your answer was submitted.', saved };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before submitting your answer.' };
      if (error.status === 403 || error.status === 404) return {
        kind: error.status === 404 ? 'unavailable' : 'error',
        message: 'This assignment is no longer available to your student account.',
      };
      if (error.status === 409) return { kind: 'conflict', message: 'A newer answer was already saved. Your changes were not saved. Copy your draft if needed, then reload the latest answer.' };
      if (error.status === 422) return { kind: 'closed', message: 'The school’s submission deadline has passed. Your changes were not saved.' };
      if (error.status === 400) return { kind: 'error', message: 'Check your answer, then try again.' };
    }
    return { kind: 'unconfirmed', message: UNCONFIRMED_STUDENT_ANSWER };
  }
}
