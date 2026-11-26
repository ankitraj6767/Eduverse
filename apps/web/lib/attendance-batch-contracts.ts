import { z } from 'zod';
import { attendanceMarkSchema, attendanceRosterRowSchema, type AttendanceStatus } from './attendance-contracts.ts';
import { correctionScope, type CorrectionScope } from './attendance-correction-contracts.ts';
import { cursorSchema } from './contracts.ts';

export const ATTENDANCE_BATCH_LIMIT = 50;
export const attendanceBatchQuery = correctionScope.omit({ schoolId: true, yearId: true, classId: true }).extend({
  year: z.uuid(), class: z.uuid(), after: cursorSchema.optional(), view: z.enum(['school', 'assigned']),
});
export const attendanceBatchContext = correctionScope.extend({ after: cursorSchema, view: z.enum(['school', 'assigned']) });
export const attendanceBatchCapabilities = z.object({ requiresApprovalForExisting: z.boolean(), closed: z.boolean() });
const item = z.object({
  studentId: z.uuid(), status: attendanceMarkSchema.shape.status,
  expectedRevision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1),
});
export const attendanceBatchInput = z.object({ marks: z.array(item).min(1).max(ATTENDANCE_BATCH_LIMIT) }).strict()
  .refine(({ marks }) => new Set(marks.map(({ studentId }) => studentId)).size === marks.length);
export const attendanceBatchOutput = z.object({ marks: z.array(attendanceMarkSchema).min(1).max(ATTENDANCE_BATCH_LIMIT) });
export const attendanceBatchRoster = z.array(attendanceRosterRowSchema).max(ATTENDANCE_BATCH_LIMIT + 1)
  .refine((rows) => new Set(rows.map(({ studentId }) => studentId)).size === rows.length &&
    new Set(rows.map(({ studentNumber }) => studentNumber)).size === rows.length);
export type AttendanceBatchInput = z.output<typeof attendanceBatchInput>;
export type AttendanceBatchOutput = z.output<typeof attendanceBatchOutput>;
export type AttendanceBatchContext = z.output<typeof attendanceBatchContext>;
export type AttendanceBatchRow = z.output<typeof attendanceRosterRowSchema>;
export type AttendanceBatchCapabilities = z.output<typeof attendanceBatchCapabilities>;
export type AttendanceDraft = Record<string, AttendanceStatus>;

export function attendanceBatchUrl(scope: CorrectionScope, view: AttendanceBatchContext['view'], after?: string) {
  return '/workspace/' + scope.schoolId + '/attendance/batch?' + new URLSearchParams({
    year: scope.yearId, class: scope.classId, date: scope.date, view, ...(after ? { after } : {}),
  });
}
export function exactBatchResult(input: AttendanceBatchInput, output: AttendanceBatchOutput) {
  return output.marks.length === input.marks.length && output.marks.every((saved, index) => {
    const sent = input.marks[index];
    return saved.studentId === sent.studentId && saved.status === sent.status && saved.revision === sent.expectedRevision + 1;
  });
}
export function eligibleForBatch(row: AttendanceBatchRow, capabilities: AttendanceBatchCapabilities) {
  return !capabilities.closed && (row.revision === null ||
    (!capabilities.requiresApprovalForExisting && row.revision < Number.MAX_SAFE_INTEGER));
}
export function prepareBatch(rows: AttendanceBatchRow[], draft: AttendanceDraft, capabilities: AttendanceBatchCapabilities) {
  return rows.flatMap((row) => {
    const status = draft[row.studentId];
    if (!status || status === row.status || !eligibleForBatch(row, capabilities)) return [];
    return [{ studentId: row.studentId, status, expectedRevision: row.revision ?? 0 }];
  });
}
