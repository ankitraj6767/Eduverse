'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, createStudent } from '../../../lib/api';
import { appOrigin, sessionToken } from '../../../lib/auth';
import { createStudentSchema, schoolIdSchema } from '../../../lib/contracts';

export type CreateState = { kind: 'idle' | 'error' | 'success', message?: string };

export async function addStudent(schoolId: string, _previous: CreateState, form: FormData): Promise<CreateState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const id = schoolIdSchema.safeParse(schoolId);
  if (!id.success) return { kind: 'error', message: 'School not available.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before creating a record.' };
  const fields = createStudentSchema.safeParse({
    studentNumber: form.get('studentNumber'), displayName: form.get('displayName'),
  });
  if (!fields.success) return { kind: 'error', message: 'Enter a valid student number and name.' };
  try { await createStudent(token, id.data, fields.data); }
  catch (error) {
    if (error instanceof ApiError) {
      const message = ({ 401: 'Sign in again before creating a record.', 403: 'You do not have permission to create a student.',
        409: 'That student number is already in use at this school.', 400: 'Check the student number and name.'
      } as Record<number, string>)[error.status];
      if (message) return { kind: 'error', message };
    }
    return { kind: 'error', message: 'We could not confirm the new record. Check the directory before trying again.' };
  }
  revalidatePath('/workspace/' + id.data);
  return { kind: 'success', message: 'Student record created.' };
}
