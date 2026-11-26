'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { updateStudentRecord } from '../../../../../lib/student-record-api';
import { STUDENT_READ, STUDENT_UPDATE, studentRevisionSchema, type StudentRecord } from '../../../../../lib/student-record-contracts';

export type StudentEditState = { kind: 'idle' | 'success' | 'error' | 'conflict'; message?: string; saved?: StudentRecord };
const fail = (message: string): StudentEditState => ({ kind: 'error', message });

export async function saveStudentName(schoolId: string, studentId: string, form: FormData): Promise<StudentEditState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const school = schoolIdSchema.safeParse(schoolId);
  const student = schoolIdSchema.safeParse(studentId);
  if (!school.success || !student.success) return fail('The student record is not available.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before changing this record.');
  const body = studentRevisionSchema.safeParse({ displayName: form.get('displayName'), expectedRevision: form.get('expectedRevision') });
  if (!body.success) return fail('Enter a valid display name and try again.');
  try {
    const membership = (await memberships(token)).find(({ id }) => id === school.data);
    if (!membership || ![STUDENT_READ, STUDENT_UPDATE].every((key) => membership.permissions.includes(key))) {
      return fail('You do not have permission to edit this record.');
    }
    const saved = await updateStudentRecord(token, school.data, student.data, body.data);
    const workspace = '/workspace/' + school.data;
    revalidatePath(workspace);
    revalidatePath(workspace + '/academics');
    revalidatePath(workspace + '/attendance');
    revalidatePath(workspace + '/students/' + student.data);
    return { kind: 'success', message: 'Display name saved.', saved };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 400) return fail('Check the display name and try again.');
      if (error.status === 401) return fail('Sign in again before changing this record.');
      if (error.status === 403) return fail('You do not have permission to edit this record.');
      if (error.status === 404) return fail('The student record is no longer available.');
      if (error.status === 409) return { kind: 'conflict',
        message: 'Another editor changed this record. Your draft was not saved. Copy anything you want to keep, then reload before trying again.' };
    }
    return fail('We could not confirm the save. Reload the student record before trying again.');
  }
}
