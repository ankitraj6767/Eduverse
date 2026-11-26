'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, academicClasses, memberships } from '../../../../lib/api';
import { sessionToken, appOrigin } from '../../../../lib/auth';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { subjects, terms } from '../../../../lib/curriculum-api';
import { createExam, changeExam } from '../../../../lib/exam-api';
import { changeExamSchema, EXAMS_MANAGE, newExamFields, newExamSchema } from '../../../../lib/exam-contracts';

export type ExamActionState = { kind: 'idle' | 'success' | 'error' | 'conflict'; message?: string };
const fail = (message: string): ExamActionState => ({ kind: 'error', message });
async function manager(schoolId: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: fail('Request not permitted.') };
  const id = schoolIdSchema.safeParse(schoolId);
  if (!id.success) return { error: fail('Select a valid school.') };
  const token = await sessionToken();
  if (!token) return { error: fail('Sign in again before changing the calendar.') };
  const school = (await memberships(token)).find((record) => record.id === id.data);
  if (!school?.permissions.includes(EXAMS_MANAGE)) return { error: fail('You cannot manage exam sessions for this school.') };
  return { school, token };
}
function errors(cause: unknown, mode: 'create' | 'state'): ExamActionState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return fail('Check the exam date, local times and selected class, subject and term.');
    if (cause.status === 401) return fail('Sign in again before changing the calendar.');
    if (cause.status === 403) return fail('You cannot make this change, or the school’s exams module is disabled.');
    if (cause.status === 404) return fail('That exam session, class, term or subject is no longer available.');
    if (cause.status === 409) return mode === 'create' ?
      fail('An exam already overlaps this class or room. Choose a different time or room.') :
      { kind: 'conflict', message: 'This session changed or was cancelled. Reload the calendar before making another change.' };
  }
  return fail('The change could not be confirmed. Check the calendar before retrying.');
}

export async function addExamDraft(schoolId: string, form: FormData): Promise<ExamActionState> {
  try {
    const auth = await manager(schoolId);
    if (auth.error) return auth.error;
    if (!auth.school.permissions.includes(ACADEMICS_READ)) return fail('Academic catalog access is required to choose the term, class and subject.');
    const body = newExamSchema.safeParse(Object.fromEntries(newExamFields.map((key) => [key, form.get(key)])));
    if (!body.success) return fail('Choose valid options and a same-day end time after the start.');
    const value = body.data;
    const [classes, yearTerms, yearSubjects] = await Promise.all([
      academicClasses(auth.token, auth.school.id, value.yearId),
      terms(auth.token, auth.school.id, value.yearId),
      subjects(auth.token, auth.school.id, value.yearId),
    ]);
    const term = yearTerms.find(({ id }) => id === value.termId);
    if (!term || !classes.some(({ id, yearId }) => id === value.classId && yearId === value.yearId) ||
      !yearSubjects.some(({ id }) => id === value.subjectId)) return fail('Choose a class, term and subject from the selected school year.');
    if (value.examOn < term.startsOn || value.examOn > term.endsOn) return fail('Choose an exam date within the selected term.');
    await createExam(auth.token, auth.school.id, value);
    revalidatePath('/workspace/' + auth.school.id + '/exams');
    return { kind: 'success', message: 'Exam draft created. It is not visible to students or families.' };
  } catch (cause) { return errors(cause, 'create'); }
}

export async function updateExamState(schoolId: string, rawExamId: string, form: FormData): Promise<ExamActionState> {
  try {
    const auth = await manager(schoolId);
    if (auth.error) return auth.error;
    const id = schoolIdSchema.safeParse(rawExamId);
    const body = changeExamSchema.safeParse({ expectedRevision: form.get('expectedRevision'), state: form.get('state') });
    if (!id.success || !body.success || form.get('confirm') !== 'on') return fail('Select and confirm a calendar change.');
    const row = await changeExam(auth.token, auth.school.id, id.data, body.data);
    revalidatePath('/workspace/' + auth.school.id + '/exams');
    revalidatePath('/workspace/' + auth.school.id + '/my-exams');
    return { kind: 'success', message: row.state === 'CANCELLED' ? 'Exam cancelled. This change cannot be undone.' :
      row.state === 'PUBLISHED' ? 'Exam published to linked calendars. No notifications were sent.' : 'Exam returned to draft.' };
  } catch (cause) { return errors(cause, 'state'); }
}
