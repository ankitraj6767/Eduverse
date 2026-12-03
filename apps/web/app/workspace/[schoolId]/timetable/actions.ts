'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { ACADEMICS_MANAGE, ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { createTimetablePeriod } from '../../../../lib/curriculum-api';
import { newPeriodSchema } from '../../../../lib/curriculum-contracts';
import { timetableScheduleUnconfirmed } from '../../../../lib/timetable-period-recovery';

export type TimetableState = { kind: 'idle' | 'success' | 'error' | 'unconfirmed'; message?: string };
type Context = { schoolId: string; yearId: string; classId: string; termId: string };
const fail = (message: string): TimetableState => ({ kind: 'error', message });

export async function schedulePeriod(context: Context, form: FormData): Promise<TimetableState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const { schoolId, yearId, classId, termId } = context;
  if (![schoolId, yearId, classId, termId].every((id) => schoolIdSchema.safeParse(id).success))
    return fail('Class or term not available.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before saving.');
  const fields = newPeriodSchema.safeParse({
    subjectId: form.get('subjectId'), weekday: form.get('weekday'), startsAt: form.get('startsAt'), endsAt: form.get('endsAt'),
    room: form.get('room'), teacherSubject: form.get('teacherSubject'),
  });
  if (!fields.success) return fail('Choose a subject and weekday. The end time must be after the start time on the same school day.');
  let attempted = false;
  try {
    const membership = (await memberships(token)).find((item) => item.id === schoolId);
    if (!membership || ![ACADEMICS_READ, ACADEMICS_MANAGE].every((key) => membership.permissions.includes(key)))
      return fail('You do not have permission to schedule a period.');
    attempted = true;
    await createTimetablePeriod(token, schoolId, yearId, classId, termId, fields.data);
    revalidatePath('/workspace/' + schoolId + '/timetable');
    return { kind: 'success', message: 'Weekly period scheduled.' };
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return fail('Check the period details and school-local times.');
      if (cause.status === 401) return fail('Sign in again before saving.');
      if (cause.status === 403) return fail('You do not have permission to schedule a period.');
      if (cause.status === 404) return fail('A class, term, subject or active teacher assignment was not found for this school.');
      if (cause.status === 409) return fail('Timetable clash: the class, assigned teacher or room is already booked at this time during an overlapping term. Choose another time or room.');
    }
    return attempted ? timetableScheduleUnconfirmed : fail('Could not check scheduling access. Try again.');
  }
}
