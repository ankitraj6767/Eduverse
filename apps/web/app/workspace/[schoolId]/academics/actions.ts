'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, createAcademicClass, createAcademicYear, memberships, placeStudent } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { canOpenAcademicPlacement, openAcademicPlacement } from '../../../../lib/academic-placement-entry';
import { ACADEMICS_MANAGE, newAcademicClassSchema, newAcademicYearSchema, schoolIdSchema } from '../../../../lib/contracts';

export type AcademicState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed'; message?: string };
type AcademicChange = { kind: 'year' } | { kind: 'class'; yearId: string } | { kind: 'placement'; yearId: string; classId: string; placement?: string };
const fail = (message: string): AcademicState => ({ kind: 'error', message });

export async function saveAcademic(schoolId: string, change: AcademicChange, form: FormData): Promise<AcademicState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const id = schoolIdSchema.safeParse(schoolId);
  if (!id.success) return fail('School not available.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before saving.');
  const exactPlacement = change.kind === 'placement' && change.placement !== undefined;
  try {
    const school = (await memberships(token)).find((item) => item.id === id.data);
    if (!school?.permissions.includes(ACADEMICS_MANAGE)) return fail('You do not have permission to make this change.');
    let message: string;
    if (change.kind === 'year') {
      const body = newAcademicYearSchema.safeParse({
        label: form.get('label'), startsOn: form.get('startsOn'), endsOn: form.get('endsOn'),
      });
      if (!body.success) return fail('Enter a year name and valid dates. The end cannot be before the start.');
      await createAcademicYear(token, id.data, body.data);
      message = 'Academic year created.';
    } else if (change.kind === 'class') {
      const year = schoolIdSchema.safeParse(change.yearId);
      const body = newAcademicClassSchema.safeParse({ label: form.get('label'), section: form.get('section') });
      if (!year.success || !body.success) return fail('Enter a class name and section.');
      await createAcademicClass(token, id.data, year.data, body.data);
      message = 'Class created.';
    } else if (change.kind === 'placement') {
      if (!school.permissions.includes('students.read')) return fail('Student record access is required for placement.');
      const year = schoolIdSchema.safeParse(change.yearId);
      const classId = schoolIdSchema.safeParse(change.classId);
      const student = schoolIdSchema.safeParse(form.get('studentId'));
      if (!year.success || !classId.success || !student.success) return fail('Choose a student from this school.');
      if (change.placement !== undefined) {
        const entry = canOpenAcademicPlacement(school.permissions)
          ? await openAcademicPlacement(key(), change.placement, token, id.data) : null;
        if (!entry?.target || entry.student !== student.data || entry.target.year !== year.data || entry.target.classId !== classId.data)
          return fail('Reopen placement from the exact student record and confirm the selected class again.');
      }
      const result = await placeStudent(token, id.data, year.data, student.data, classId.data);
      if (result.studentId !== student.data || result.yearId !== year.data || result.classId !== classId.data) {
        throw new Error('Unexpected placement response');
      }
      message = 'Student placed in this class.';
    } else {
      return fail('Request not permitted.');
    }
    revalidatePath('/workspace/' + id.data + '/academics');
    return { kind: 'success', message };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return fail('Sign in again before saving.');
      if (error.status === 403) return fail('You do not have permission to make this change.');
      if (error.status === 404) return fail('This student, class, or year is not available in this school.');
      if (error.status === 409) {
        const message = change.kind === 'year' ? 'An academic year with that name already exists.' :
          change.kind === 'class' ? 'That class and section already exist for this year.' :
            'This student is already placed in a different class for this academic year. Their placement was not changed.';
        return exactPlacement ? { kind: 'conflict', message } : fail(message);
      }
      if (error.status === 400) return fail('Check your entries and try again.');
    }
    return exactPlacement
      ? { kind: 'unconfirmed', message: 'We could not confirm the placement. Check the existing placement before trying again.' }
      : fail('We could not confirm the change. Reload the page and check before trying again.');
  }
}
