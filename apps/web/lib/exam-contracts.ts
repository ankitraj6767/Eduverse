import { z } from 'zod';

export const EXAMS_READ = 'exams.read';
export const EXAMS_MANAGE = 'exams.manage';
export const EXAM_PAGE_SIZE = 25;
export const examStateSchema = z.enum(['DRAFT', 'PUBLISHED', 'CANCELLED']);
const id = z.uuid();
const date = z.iso.date();
const clock = z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/);
const title = z.string().trim().min(1).max(140);
const safeRevision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const ordered = (value: { startsAt: string; endsAt: string }) => value.endsAt > value.startsAt;

const examTiming = z.object({ title, examOn: date, startsAt: clock, endsAt: clock });
const examContext = z.object({ yearId: id, termId: id, classId: id, subjectId: id });
const projection = examTiming.extend({
  id, classLabel: z.string().min(1).max(100), section: z.string().min(1).max(80),
  subjectLabel: z.string().min(1).max(100), room: z.string().max(100).nullable(),
});
export const personalExamSchema = projection.refine(ordered);
export const staffExamSchema = projection.extend(examContext.shape).extend({
  state: examStateSchema, revision: safeRevision,
}).refine(ordered);
export const newExamSchema = examTiming.extend(examContext.shape).extend({
  room: z.string().trim().max(100).transform((value) => value || null),
}).refine(ordered);
export const newExamFields = ['yearId', 'termId', 'classId', 'subjectId', 'title', 'examOn', 'startsAt', 'endsAt', 'room'] as const;
export const changeExamSchema = z.object({
  state: examStateSchema,
  expectedRevision: z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number).pipe(safeRevision.max(Number.MAX_SAFE_INTEGER - 1)),
});
export type PersonalExam = z.output<typeof personalExamSchema>;
export type StaffExam = z.output<typeof staffExamSchema>;
export type NewExam = z.output<typeof newExamSchema>;
export type ExamChange = z.output<typeof changeExamSchema>;

export const examDateOrder = (a: PersonalExam, b: PersonalExam) =>
  a.examOn.localeCompare(b.examOn) || a.startsAt.localeCompare(b.startsAt) || a.id.localeCompare(b.id);
