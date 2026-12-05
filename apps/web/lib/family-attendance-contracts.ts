import { z } from 'zod';
import { attendanceMarkSchema } from './attendance-contracts.ts';
import { calendarDay, calendarWindowSchema } from './calendar-event-contracts.ts';

export const FAMILY_ATTENDANCE_PAGE = 24;
const id = z.uuid();
const cursorPattern = /^\d{4}-\d{2}-\d{2}~[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const attendanceCursor = z.string().length(47).regex(cursorPattern)
  .refine((text) => calendarDay.safeParse(text.slice(0, 10)).success);
const name = (max: number) => z.string().trim().min(1).max(max);
export const familyAttendanceRow = z.object({
  cursor: attendanceCursor, date: calendarDay, status: attendanceMarkSchema.shape.status,
  classLabel: name(100), section: name(80), yearLabel: name(100),
}).refine(({ cursor, date }) => cursor.slice(0, 10) === date);
export const familyAttendanceOwner = z.object({ mode: z.enum(['student', 'children']).optional(),
  child: id.optional(), childAfter: id.optional(),
}).refine(({ mode, child, childAfter }) => (!(child || childAfter) || mode === 'children'));
export const familyAttendanceRange = z.object({ from: calendarDay, to: calendarDay, after: attendanceCursor.optional() })
  .refine(({ from, to, after }) => calendarWindowSchema.safeParse({ from, to }).success &&
    (!after || (after.slice(0, 10) >= from && after.slice(0, 10) <= to)));
export type FamilyAttendanceOwner = z.output<typeof familyAttendanceOwner>;
export type FamilyAttendanceRange = z.output<typeof familyAttendanceRange>;
export type FamilyAttendanceRow = z.output<typeof familyAttendanceRow>;

export function attendanceSelection(query: Record<string, string | string[] | undefined>) {
  if (query.from === undefined && query.to === undefined && query.after === undefined) return { kind: 'empty' } as const;
  const range = familyAttendanceRange.safeParse(query);
  return range.success ? { kind: 'valid', range: range.data } as const : { kind: 'invalid' } as const;
}
export function inAttendanceOrder(rows: FamilyAttendanceRow[], range: FamilyAttendanceRange) {
  let previous = range.after;
  for (const row of rows) {
    if (row.date < range.from || row.date > range.to || (previous && row.cursor >= previous)) return false;
    previous = row.cursor;
  }
  return true;
}
export function familyAttendanceUrl(schoolId: string, owner: FamilyAttendanceOwner = {}, range?: FamilyAttendanceRange) {
  const params = new URLSearchParams({
    ...(owner.mode ? { mode: owner.mode } : {}),
    ...(owner.child ? { child: owner.child } : {}),
    ...(owner.childAfter ? { childAfter: owner.childAfter } : {}),
    ...(range ? { from: range.from, to: range.to, ...(range.after ? { after: range.after } : {}) } : {}),
  });
  return '/workspace/' + schoolId + '/my-attendance' + (params.size ? '?' + params : '');
}

export const linkedAttendancePointQuery = z.strictObject({ childAfter: id.optional() });

export function linkedAttendancePointUrl(schoolId: string, child: string, date: string, year: string, childAfter?: string) {
  const point = familyAttendanceUrl(schoolId) + '/children/' + child + '/' + date + '/' + year;
  return childAfter ? point + '?' + new URLSearchParams({ childAfter }) : point;
}
