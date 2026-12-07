import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { isCompleteAttendancePoint, ownAttendancePoint, selectOwnAttendancePoint } from './own-attendance-point';
import {
  familyAttendanceRange, familyAttendanceRow, FAMILY_ATTENDANCE_PAGE, inAttendanceOrder, type FamilyAttendanceRange,
} from './family-attendance-contracts';

export class IncompleteFamilyAttendancePageError extends Error {
  constructor() { super('Incomplete recorded attendance response'); }
}

export async function familyAttendance(token: string, schoolId: string, range: FamilyAttendanceRange, child?: string) {
  const scope = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-attendance' +
    (child ? '/children/' + z.uuid().parse(child) : '');
  const { from, to, after } = familyAttendanceRange.parse(range);
  const query = new URLSearchParams({ from, to, limit: String(FAMILY_ATTENDANCE_PAGE + 1), ...(after ? { after } : {}) });
  const result = await response(scope + '?' + query, token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteFamilyAttendancePageError();
  }
  const rows = z.array(familyAttendanceRow).max(FAMILY_ATTENDANCE_PAGE + 1).parse(await result.json());
  if (!inAttendanceOrder(rows, range)) throw new Error('Unexpected attendance range or order');
  return rows;
}

async function exactAttendancePoint(token: string, schoolId: string, date: string, year: string, child?: string) {
  const point = ownAttendancePoint(date, year);
  if (!point) return null;
  const scope = '/api/v1/schools/' + z.uuid().parse(schoolId) + '/my-attendance' +
    (child === undefined ? '' : '/children/' + z.uuid().parse(child));
  const result = await response(scope + '?' + point.query, token);
  // The native own-attendance endpoint returns a bare no-store policy. Do not
  // present a cached exact mark as current even when its date and year match.
  const missingOwnPrivacy = child === undefined &&
    result.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store';
  if (!isCompleteAttendancePoint(result.status, result.headers) || missingOwnPrivacy) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete recorded attendance response');
  }
  const rows = z.array(familyAttendanceRow).max(1).parse(await result.json());
  return selectOwnAttendancePoint(point, rows);
}

export function exactOwnAttendancePoint(token: string, schoolId: string, date: string, year: string) {
  return exactAttendancePoint(token, schoolId, date, year);
}

export function exactLinkedChildAttendancePoint(token: string, schoolId: string, child: string, date: string, year: string) {
  return exactAttendancePoint(token, schoolId, date, year, z.uuid().parse(child));
}
