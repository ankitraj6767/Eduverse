import { z } from 'zod';
import { attendanceBatchContext, attendanceBatchInput, ATTENDANCE_BATCH_LIMIT, type AttendanceBatchContext } from './attendance-batch-contracts.ts';

export const reviewedAttendanceCapability = z.strictObject({ enabled: z.literal(true) });
export const reviewedAttendanceInput = z.strictObject({operationId:z.uuid(),marks:attendanceBatchInput.shape.marks})
  .refine(({marks})=>new Set(marks.map((mark)=>mark.studentId)).size===marks.length);
export const reviewedAttendanceReceipt = z.strictObject({
  operationId:z.uuid(), appliedCount:z.number().int().min(1).max(ATTENDANCE_BATCH_LIMIT),
});
export const reviewedAttendanceVerification = z.strictObject({receipt:reviewedAttendanceReceipt.nullable()});
export const reviewedAttendanceSessionBinding = z.string().regex(/^[a-f0-9]{64}$/);
export const reviewedAttendanceAttempt = z.strictObject({context:attendanceBatchContext,input:reviewedAttendanceInput});
export type ReviewedAttendanceInput = z.output<typeof reviewedAttendanceInput>;
export type ReviewedAttendanceReceipt = z.output<typeof reviewedAttendanceReceipt>;
export type ReviewedAttendanceAttempt = z.output<typeof reviewedAttendanceAttempt>;
export function matchingReviewedReceipt(input:ReviewedAttendanceInput, receipt:ReviewedAttendanceReceipt) {
  return receipt.operationId===input.operationId&&receipt.appliedCount===input.marks.length;
}
export function reviewedAttendanceUrl(context:AttendanceBatchContext, after=context.after) {
  return '/workspace/'+context.schoolId+'/attendance/batch/reviewed?'+new URLSearchParams({
    year:context.yearId, class:context.classId, date:context.date, view:context.view, ...(after?{after}:{}),
  });
}
