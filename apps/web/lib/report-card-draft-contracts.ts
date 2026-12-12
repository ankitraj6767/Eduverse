import { z } from 'zod';
import { reportTemplateSchema } from './report-template-contracts.ts';

export const REPORT_CARD_DRAFT = 'reports.cards.draft';
export const REPORT_CARD_APPROVE = 'reports.cards.approve';
export const REPORT_REMARK_LIMIT = 1600;
export const reportDraftUnconfirmedMessage = 'We could not confirm the save. Copy any remarks you want to keep, then open the latest draft before trying again.';
const id = z.uuid();
const numericRevision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const exactNumericText = z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number);
const readVersion = exactNumericText.pipe(numericRevision.min(1));
export const reportCardScopeSchema = z.object({ schoolId: id, yearId: id, termId: id, studentId: id });
export const reportCardDraftQuery = z.object({ version: readVersion.optional(), check: z.literal('1').optional(), template: id.optional(), after: id.optional() });
const remarkText = z.string().trim().max(REPORT_REMARK_LIMIT)
  .refine((value) => !/[\p{Cf}\x00-\x09\x0B\x0C\x0E-\x1F\x7F-\x9F]/u.test(value));
const remark = remarkText.nullish().transform((value) => value || null);
export const reportCardDraftInputSchema = z.object({
  templateId: id,
  expectedRevision: exactNumericText.pipe(numericRevision.max(Number.MAX_SAFE_INTEGER - 1)),
  teacherRemarks: remark, principalRemarks: remark,
});
const student = z.string().trim().min(1).max(160);
const classLabel = z.string().trim().min(1).max(100);
const section = z.string().trim().min(1).max(80);
const termLabel = z.string().trim().min(1).max(100);
export const reportCardContextSchema = z.object({
  classId: id, classLabel, section, studentName: student, termLabel,
  startsOn: z.iso.date(), endsOn: z.iso.date(),
}).refine(({ startsOn, endsOn }) => startsOn <= endsOn);
const points = z.number().min(0).max(999999.99).refine((value) => Number(value.toFixed(2)) === value);
const snapshotExam = z.object({
  examId: id, markVersion: numericRevision.min(1),
  examTitle: z.string().trim().min(1).max(140), subjectLabel: z.string().trim().min(1).max(100),
  status: z.enum(['SCORED', 'ABSENT', 'EXEMPT']),
  points: points.nullish().transform((value) => value ?? null),
  maximumPoints: points.refine((value) => value >= 0.01),
  gradeLabel: z.string().trim().max(80).nullish(),
}).refine(({ status, points: earned, maximumPoints, gradeLabel }) =>
  status === 'SCORED' ? earned !== null && earned <= maximumPoints :
    earned === null && (gradeLabel ?? null) === null);
const snapshotAttendance = z.object({
  status: z.enum(['PRESENT', 'ABSENT', 'LATE', 'EXCUSED']),
  recordedDays: z.number().int().min(1).max(2147483647),
});
const snapshot = z.object({
  studentName: student, classLabel, section, termLabel,
  templateLabel: z.string().trim().min(1).max(120),
  sections: reportTemplateSchema.shape.sections,
  exams: z.array(snapshotExam).max(100),
  attendance: z.array(snapshotAttendance).max(4),
  teacherRemarks: remark, principalRemarks: remark,
}).refine((content) => {
  const kinds = new Set(content.sections.map(({ kind }) => kind));
  return (!content.exams.length || kinds.has('EXAM_RESULTS')) &&
    (!content.attendance.length || kinds.has('ATTENDANCE_SUMMARY')) &&
    // A snapshot holds one released mark per exam, even if titles or scores match.
    new Set(content.exams.map(({ examId }) => examId.toLowerCase())).size === content.exams.length &&
    new Set(content.attendance.map(({ status }) => status)).size === content.attendance.length &&
    (!content.teacherRemarks || kinds.has('TEACHER_REMARKS')) &&
    (!content.principalRemarks || kinds.has('PRINCIPAL_REMARKS'));
});

export const reportCardDraftSchema = z.object({
  id, templateId: id, cardRevision: numericRevision.min(1), version: numericRevision.min(1), content: snapshot,
}).refine(({ cardRevision, version }) => version <= cardRevision);

export type ReportCardScope = z.output<typeof reportCardScopeSchema>;
export type ReportCardDraftInput = z.output<typeof reportCardDraftInputSchema>;
export type ReportCardDraft = z.output<typeof reportCardDraftSchema>;
export type ReportCardContext = z.output<typeof reportCardContextSchema>;

export function reportCardDraftUrl(scope: ReportCardScope, query: { version?: number; check?: true; template?: string; after?: string } = {}) {
  const { schoolId, yearId, termId, studentId } = scope;
  const params = new URLSearchParams({
    ...(query.version !== undefined ? { version: String(query.version) } : {}), ...(query.check ? { check: '1' } : {}),
    ...(query.template ? { template: query.template } : {}), ...(query.after ? { after: query.after } : {}),
  });
  return '/workspace/' + schoolId + '/report-cards/' + yearId + '/' + termId + '/' + studentId + (params.size ? '?' + params : '');
}
