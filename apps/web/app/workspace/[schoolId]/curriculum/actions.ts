'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { academicYears, ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { ACADEMICS_MANAGE, ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { createSubject, createTerm } from '../../../../lib/curriculum-api';
import { newSubjectSchema, newTermSchema } from '../../../../lib/curriculum-contracts';

export type CurriculumState = { kind: 'idle' | 'success' | 'error'; message?: string };
function fail(message: string): CurriculumState { return { kind: 'error', message }; }

export async function saveCurriculum(schoolId: string, yearId: string, kind: 'term' | 'subject', form: FormData): Promise<CurriculumState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  if (![schoolId, yearId].every((id) => schoolIdSchema.safeParse(id).success)) return fail('Academic year not available.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before saving.');
  try {
    const school = (await memberships(token)).find(({ id }) => id === schoolId);
    if (!school || ![ACADEMICS_READ, ACADEMICS_MANAGE].every((key) => school.permissions.includes(key)))
      return fail('You do not have permission to change this curriculum.');
    const year = (await academicYears(token, schoolId)).find(({ id }) => id === yearId);
    if (!year) return fail('Academic year not available.');
    if (kind === 'term') {
      const checked = newTermSchema.safeParse({ label: form.get('label'), startsOn: form.get('startsOn'), endsOn: form.get('endsOn') });
      if (!checked.success || checked.data.startsOn < year.startsOn || checked.data.endsOn > year.endsOn)
        return fail('Enter a term name and dates within the academic year. The end cannot be before the start.');
      await createTerm(token, schoolId, yearId, checked.data);
    } else if (kind === 'subject') {
      const checked = newSubjectSchema.safeParse({ label: form.get('label'), code: form.get('code') });
      if (!checked.success) return fail('Enter a subject name and a valid subject code.');
      await createSubject(token, schoolId, yearId, checked.data);
    } else return fail('Request not permitted.');
    revalidatePath('/workspace/' + schoolId + '/curriculum');
    revalidatePath('/workspace/' + schoolId + '/timetable');
    return { kind: 'success', message: kind === 'term' ? 'Academic term created.' : 'Subject created.' };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return fail('Check the information and try again.');
      if (cause.status === 401) return fail('Sign in again before saving.');
      if (cause.status === 403) return fail('You do not have permission to change this curriculum.');
      if (cause.status === 404) return fail('Academic year no longer available.');
      if (cause.status === 409) return fail(kind === 'term' ? 'A term with that name already exists for this year.' :
        'A subject with that code already exists for this year.');
    }
    return fail('We could not confirm the save. Reload the list before trying again.');
  }
}
