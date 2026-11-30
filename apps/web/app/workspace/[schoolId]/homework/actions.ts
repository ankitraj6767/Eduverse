'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { createHomework, homeworkOptions, publishHomework } from '../../../../lib/homework-api';
import { HOMEWORK_MANAGE, homeworkPublicationSchema, homeworkScopeSchema, newHomeworkSchema, type HomeworkScope } from '../../../../lib/homework-contracts';

export type HomeworkState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed'; message?: string; saved?: { published: boolean; revision: number } };
const error = (message: string): HomeworkState => ({ kind: 'error', message });
const draftUnconfirmed: HomeworkState = { kind: 'unconfirmed',
  message: 'We could not confirm the draft was saved. Check the class homework list before trying again.' };

async function authorize(value: HomeworkScope) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: error('Request not permitted.') };
  const scope = homeworkScopeSchema.safeParse(value);
  if (!scope.success) return { error: error('Select a valid school class.') };
  const token = await sessionToken();
  if (!token) return { error: error('Sign in again before changing class homework.') };
  const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
  if (!school?.permissions.includes(HOMEWORK_MANAGE)) return { error: error('You cannot change homework for this class.') };
  const options = await homeworkOptions(token, scope.data);
  if (!options.canManage) return { error: error('You cannot change homework for this class.') };
  return { scope: scope.data, token, options };
}

function failure(cause: unknown, fallback = error('The update could not be confirmed. Check the class homework list before retrying.')): HomeworkState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return error('Check the subject, term and due date and try again.');
    if (cause.status === 401) return error('Sign in again before changing class homework.');
    if (cause.status === 403) return error('You cannot change homework for this class.');
    if (cause.status === 404) return error('That class, homework, term or subject is no longer available here.');
    if (cause.status === 409) return { kind: 'conflict', message: 'Homework changed. Reload to review the latest publication status before trying again.' };
  }
  return fallback;
}

export async function saveHomeworkDraft(scope: HomeworkScope, form: FormData): Promise<HomeworkState> {
  try {
    const auth = await authorize(scope);
    if (auth.error) return auth.error;
    const body = newHomeworkSchema.safeParse(Object.fromEntries(['termId', 'subjectId', 'title', 'instructions', 'dueOn'].map((key) => [key, form.get(key)])));
    if (!body.success) return error('Enter a title, instructions and due date, and choose a term and subject.');
    const term = auth.options.terms.find(({ id }) => id === body.data.termId);
    if (!term || !auth.options.subjects.some(({ id }) => id === body.data.subjectId)) return error('Choose a term and subject from this class’s school year.');
    if (body.data.dueOn < term.startsOn || body.data.dueOn > term.endsOn) return error('Choose a due date within the selected term.');
    try {
      await createHomework(auth.token, auth.scope, body.data);
      revalidatePath('/workspace/' + auth.scope.schoolId + '/homework');
      return { kind: 'success', message: 'Homework draft saved. It is not visible to linked families.' };
    } catch (cause) { return failure(cause, draftUnconfirmed); }
  } catch (cause) { return failure(cause, error('The class or its draft options could not be checked. No draft was sent.')); }
}

export async function setHomeworkPublication(scope: HomeworkScope, rawId: string, form: FormData): Promise<HomeworkState> {
  try {
    const auth = await authorize(scope);
    if (auth.error) return auth.error;
    if (form.get('confirm') !== 'on') return error('Confirm that you want to change family portal visibility.');
    const body = homeworkPublicationSchema.safeParse({ id: rawId, published: form.get('published'), expectedRevision: form.get('expectedRevision') });
    if (!body.success) return error('Reload the homework before changing publication.');
    const result = await publishHomework(auth.token, auth.scope, body.data);
    revalidatePath('/workspace/' + auth.scope.schoolId + '/homework');
    revalidatePath('/workspace/' + auth.scope.schoolId + '/my-homework');
    return { kind: 'success', saved: { published: result.published, revision: result.revision }, message: result.published ?
      'Published for linked families. No notifications were sent.' : 'Withdrawn from the family portal. No notifications were sent.' };
  } catch (cause) { return failure(cause); }
}
