import 'server-only';

import { z } from 'zod';
import { response } from './api';
import {
  familyAttendanceRange, familyAttendanceRow, FAMILY_ATTENDANCE_PAGE, inAttendanceOrder, type FamilyAttendanceRange,
} from './family-attendance-contracts';

export async function familyAttendance(token: string, schoolId: string, range: FamilyAttendanceRange, child?: string) {
  const scope = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-attendance' +
    (child ? '/children/' + z.uuid().parse(child) : '');
  const { from, to, after } = familyAttendanceRange.parse(range);
  const query = new URLSearchParams({ from, to, limit: String(FAMILY_ATTENDANCE_PAGE + 1), ...(after ? { after } : {}) });
  const result = await response(scope + '?' + query, token);
  const rows = z.array(familyAttendanceRow).max(FAMILY_ATTENDANCE_PAGE + 1).parse(await result.json());
  if (!inAttendanceOrder(rows, range)) throw new Error('Unexpected attendance range or order');
  return { rows, completeEnvelope: result.status === 200 && !result.headers.has('content-range') };
}
