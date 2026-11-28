import { z } from 'zod';

export const ATTENDANCE_READ = 'attendance.read';
export const ATTENDANCE_MANAGE = 'attendance.manage';

export const attendanceDateSchema = z.iso.date().refine((date) => date >= '1900-01-01' && date <= '9999-12-31');
export const attendanceStatusLabels = {
  PRESENT: 'Present',
  ABSENT: 'Absent',
  LATE: 'Late',
  EXCUSED: 'Excused',
} as const;

const attendanceStatusSchema = z.enum(Object.keys(attendanceStatusLabels) as Array<keyof typeof attendanceStatusLabels>);
export type AttendanceStatus = z.infer<typeof attendanceStatusSchema>;
const expectedRevision = z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number)
  .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1));
export const attendanceInputSchema = z.object({ status: attendanceStatusSchema, expectedRevision });
export const attendanceMarkSchema = z.object({
  studentId: z.uuid(), status: attendanceStatusSchema, revision: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),
});
export type AttendanceMark = z.output<typeof attendanceMarkSchema>;

const rosterFields = z.object({ studentId: z.uuid(), studentNumber: z.string().min(1).max(40), displayName: z.string().min(1).max(160) });
export const attendanceRosterRowSchema = z.union([
  rosterFields.extend({ status: z.null(), revision: z.null() }),
  rosterFields.extend({ status: attendanceMarkSchema.shape.status, revision: attendanceMarkSchema.shape.revision }),
]);

export class AttendanceRosterResponseError extends Error {
  constructor() { super('The dated attendance response could not be verified'); }
}

export function verifiedAttendanceRoster(value: unknown, cursor: string, maximum: number) {
  const parsed = z.array(attendanceRosterRowSchema).max(maximum).safeParse(value);
  if (!parsed.success) throw new AttendanceRosterResponseError();
  const ids = new Set<string>();
  const numbers = new Set<string>();
  for (const row of parsed.data) {
    const id = row.studentId.toLowerCase();
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(row.studentNumber) ||
        row.studentNumber === cursor || ids.has(id) || numbers.has(row.studentNumber)) {
      throw new AttendanceRosterResponseError();
    }
    ids.add(id);
    numbers.add(row.studentNumber);
  }
  return parsed.data;
}

export function canAccessAttendance(permissions: string[]) {
  return [ATTENDANCE_READ, 'academics.read', 'students.read'].every((key) => permissions.includes(key));
}

export type AttendanceMarkState = {
  kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed';
  message?: string;
  saved?: AttendanceMark;
};

export function attendanceMarkNeedsReload(kind: AttendanceMarkState['kind']): boolean {
  return kind === 'conflict' || kind === 'unconfirmed';
}

export function attendanceMarkUnconfirmed(): AttendanceMarkState {
  return { kind: 'unconfirmed', message: 'We could not confirm the mark. Reload attendance to check the current mark before trying again.' };
}
