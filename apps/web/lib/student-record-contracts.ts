import { z } from 'zod';

export const STUDENT_READ = 'students.read';
export const STUDENT_UPDATE = 'students.update';
const displayName = z.string().trim().min(1).max(160);

export const studentRecordSchema = z.object({
  id: z.uuid(), studentNumber: z.string().min(1).max(40), displayName,
  revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
export const studentRevisionSchema = z.object({
  displayName,
  expectedRevision: z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export type StudentRecord = z.output<typeof studentRecordSchema>;
export type StudentRevision = z.output<typeof studentRevisionSchema>;
