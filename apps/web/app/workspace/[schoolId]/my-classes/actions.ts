'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, markAttendance, memberships } from '../../../../lib/api';
import { assignedClasses } from '../../../../lib/assigned-class-api';
import { attendanceDateSchema, attendanceInputSchema, attendanceMarkUnconfirmed, type AttendanceMarkState } from '../../../../lib/attendance-contracts';
import { CORRECTIONS_REQUEST } from '../../../../lib/attendance-correction-contracts';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';

export type AssignedMarkContext = { schoolId: string; yearId: string; classId: string; date: string; studentId: string };
export type AssignedMarkState = AttendanceMarkState;
const fail = (message: string): AssignedMarkState => ({ kind: 'error', message });

export async function saveAssignedMark(context: AssignedMarkContext, form: FormData): Promise<AssignedMarkState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const { schoolId, yearId, classId, date, studentId } = context;
  if ([schoolId, yearId, classId, studentId].some((id) => !schoolIdSchema.safeParse(id).success) ||
      !attendanceDateSchema.safeParse(date).success) return fail('Class, date or student not available.');
  const input = attendanceInputSchema.safeParse({ status: form.get('status'), expectedRevision: form.get('expectedRevision') });
  if (!input.success) return fail('Choose an attendance status and try again.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before saving a mark.');
  let canRequestCorrection = false;
  let markAttempted = false;
  try {
    const school = (await memberships(token)).find(({ id }) => id === schoolId);
    if (!school) return fail('School workspace not available.');
    canRequestCorrection = school.permissions.includes(CORRECTIONS_REQUEST);
    const group = (await assignedClasses(token, schoolId)).find((item) => item.yearId === yearId && item.classId === classId);
    if (!group?.attendanceAvailable || !group.canMarkAttendance) return fail('You do not have permission to mark attendance for this class.');
    if (date < group.startsOn || date > group.endsOn) return fail('Choose a date within this academic year.');

    markAttempted = true;
    const saved = await markAttendance(token, schoolId, yearId, classId, date, studentId, input.data);
    if (saved.studentId !== studentId || saved.status !== input.data.status || saved.revision !== input.data.expectedRevision + 1)
      throw new Error('Unexpected attendance response');
    revalidatePath('/workspace/' + schoolId + '/my-classes');
    return { kind: 'success', message: 'Attendance saved.', saved };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return fail('Sign in again before saving a mark.');
      if (error.status === 403) return fail('Attendance is not available for your class assignment.');
      if (error.status === 404) return fail('The class or roster entry is no longer available.');
      if (error.status === 400) return fail('Marks must be within the academic year and cannot be for a future date in the school’s time zone.');
      if (error.status === 423) return fail('Attendance marking is closed for this day.');
      if (error.status === 422) return fail('This school requires an approved correction to change recorded attendance. ' +
        (canRequestCorrection ? 'Use Attendance corrections.' : 'Ask an administrator for correction access.'));
      if (error.status === 409) return { kind: 'conflict', message: 'Another editor changed this mark. Your selection was not saved. Reload before trying again.' };
    }
    return markAttempted ? attendanceMarkUnconfirmed() : fail('Attendance access could not be checked. Try again.');
  }
}
