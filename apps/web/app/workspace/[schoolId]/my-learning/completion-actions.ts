'use server';

import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { putOwnLessonCompletion } from '../../../../lib/member-learning-progress-api';
import { ownLessonCompletionTarget, type LearningCompletion } from '../../../../lib/member-learning-progress-contracts';
import { ownStudent } from '../../../../lib/student-homework-api';

export type CompletionResult =
  | { kind: 'saved'; item: LearningCompletion }
  | { kind: 'failed'; message: string; denied: boolean };

export async function saveOwnCompletion(untrusted: unknown): Promise<CompletionResult> {
  const denied = (message: string): CompletionResult => ({ kind: 'failed', denied: true, message });
  if ((await headers()).get('origin') !== appOrigin()) return denied('This request is not permitted.');
  const target = ownLessonCompletionTarget.safeParse(untrusted);
  if (!target.success) return denied('This lesson is not available for completion.');
  const { schoolId } = target.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before marking a lesson complete.');
  try {
    if (!(await memberships(token)).some(({ id }) => id === schoolId)) return denied('This school is no longer available.');
    await ownStudent(token, schoolId);
    // The exact PUT independently rechecks current placement, publication, module and lesson ownership.
    return { kind: 'saved', item: await putOwnLessonCompletion(token, target.data) };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 401) return denied('Sign in again before marking a lesson complete.');
      if ([400, 403, 404].includes(cause.status)) return denied('This lesson is no longer available for completion. Reload the course to check access.');
    }
    return { kind: 'failed', denied: false, message: 'Completion could not be confirmed. You can retry without recording it twice.' };
  }
}
