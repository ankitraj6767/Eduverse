import 'server-only';

import { ApiError, academicClasses, academicYears, memberships, response } from './api';
import { assignedClasses } from './assigned-class-api';
import { ATTENDANCE_MANAGE, canAccessAttendance } from './attendance-contracts';
import { CORRECTIONS_REQUEST } from './attendance-correction-contracts';
import {
  ATTENDANCE_BATCH_LIMIT, attendanceBatchCapabilities, attendanceBatchContext, attendanceBatchInput,
  attendanceBatchOutput, attendanceBatchRoster, exactBatchResult, type AttendanceBatchContext, type AttendanceBatchInput,
} from './attendance-batch-contracts';

function path(context: AttendanceBatchContext) {
  const { schoolId, yearId, classId, date } = attendanceBatchContext.parse(context);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/classes/' + classId + '/attendance/' + date;
}

export async function proveAttendanceBatch(token: string, context: AttendanceBatchContext) {
  const { schoolId, yearId, classId, date, view } = attendanceBatchContext.parse(context);
  const school = (await memberships(token)).find(({ id }) => id === schoolId);
  if (!school) throw new ApiError(404);
  const canRequestCorrection = school.permissions.includes(CORRECTIONS_REQUEST);
  if (view === 'assigned') {
    const group = (await assignedClasses(token, schoolId)).find((entry) => entry.yearId === yearId && entry.classId === classId);
    if (!group?.attendanceAvailable || !group.canMarkAttendance || date < group.startsOn || date > group.endsOn)
      throw new ApiError(404);
    return { schoolName: school.displayName, classLabel: group.label, section: group.section, yearLabel: group.yearLabel, canRequestCorrection };
  }
  if (!canAccessAttendance(school.permissions) || !school.permissions.includes(ATTENDANCE_MANAGE)) throw new ApiError(404);
  const [years, classes] = await Promise.all([academicYears(token, schoolId), academicClasses(token, schoolId, yearId)]);
  const year = years.find(({ id }) => id === yearId);
  const group = classes.find((entry) => entry.id === classId && entry.yearId === yearId);
  if (!year || !group || date < year.startsOn || date > year.endsOn) throw new ApiError(404);
  return { schoolName: school.displayName, classLabel: group.label, section: group.section, yearLabel: year.label, canRequestCorrection };
}

export async function readAttendanceWriteCapabilities(token: string, context: AttendanceBatchContext) {
  return attendanceBatchCapabilities.parse(await (await response(path(context) + '/batch/capabilities', token)).json());
}

export async function loadBatchPage(token: string, context: AttendanceBatchContext) {
  const scope = path(context);
  const caps = await readAttendanceWriteCapabilities(token, context);
  const query = new URLSearchParams({ after: context.after, limit: String(ATTENDANCE_BATCH_LIMIT + 1) });
  const page = attendanceBatchRoster.parse(await (await response(scope + '/roster?' + query, token)).json());
  const rows = page.slice(0, ATTENDANCE_BATCH_LIMIT);
  return { caps, rows, next: page.length > rows.length ? rows.at(-1)?.studentNumber : undefined };
}

export async function writeAttendanceBatch(token: string, context: AttendanceBatchContext, input: AttendanceBatchInput) {
  const body = attendanceBatchInput.parse(input);
  const result = attendanceBatchOutput.parse(await (await response(path(context) + '/batch', token, body, 'PUT')).json());
  if (!exactBatchResult(body, result)) throw new Error('Unexpected attendance batch response');
  return result;
}
