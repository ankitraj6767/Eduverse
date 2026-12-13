import { z } from 'zod';
import { reportTemplateSchema } from './report-template-contracts.ts';

export const FAMILY_REPORT_PAGE = 20;
const id = z.uuid();
const version = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const versionText = z.string().regex(/^[1-9][0-9]{0,15}$/).transform(Number).pipe(version);
const bounded = (length: number) => z.string().trim().min(1).max(length);
const termLabel = bounded(100);
const templateLabel = bounded(120);

export const familyReportSummary = z.object({ cursor: id, yearId: id, termId: id, termLabel, templateLabel, version });
const points = z.number().min(0).max(999999.99).refine((number) => Number(number.toFixed(2)) === number);
const exam = z.object({
  examTitle: bounded(140), subjectLabel: bounded(100), status: z.enum(['SCORED', 'ABSENT', 'EXEMPT']),
  points: points.nullish().transform((value) => value ?? null), maximumPoints: points.refine((value) => value >= 0.01),
  gradeLabel: bounded(24).nullish().transform((value) => value ?? null),
}).refine((row) => row.status === 'SCORED' ? row.points !== null && row.points <= row.maximumPoints :
  row.points === null && row.gradeLabel === null);
const attendance = z.object({
  status: z.enum(['PRESENT', 'ABSENT', 'LATE', 'EXCUSED']),
  recordedDays: z.number().int().min(1).max(2147483647),
});
const remarks = z.string().max(1600).nullish().transform((text) => text || null);
export const familyReportCard = z.object({
  version, studentName: bounded(160), classLabel: bounded(100), section: bounded(80), termLabel, templateLabel,
  sections: reportTemplateSchema.shape.sections,
  exams: z.array(exam).max(100), attendance: z.array(attendance).max(4),
  teacherRemarks: remarks, principalRemarks: remarks,
}).refine((value) => {
  const kinds = new Set(value.sections.map(({ kind }) => kind));
  return (!value.exams.length || kinds.has('EXAM_RESULTS')) &&
    (!value.attendance.length || kinds.has('ATTENDANCE_SUMMARY')) &&
    new Set(value.attendance.map(({ status }) => status)).size === value.attendance.length &&
    (!value.teacherRemarks || kinds.has('TEACHER_REMARKS')) &&
    (!value.principalRemarks || kinds.has('PRINCIPAL_REMARKS'));
});
export const familyReportQuery = z.object({
  mode: z.enum(['student', 'children']).optional(), child: id.optional(), childAfter: id.optional(),
  report: id.optional(), version: versionText.optional(), after: id.optional(),
}).refine(({ mode, child, childAfter, report, version, after }) =>
  (!!report === (version !== undefined)) && (!(child || childAfter) || mode === 'children') &&
  (!(report || after) || mode === 'student' || (mode === 'children' && !!child)));
export type FamilyReportSummary = z.output<typeof familyReportSummary>;
export type FamilyReportCard = z.output<typeof familyReportCard>;
export type FamilyReportQuery = z.output<typeof familyReportQuery>;

export class InvalidReleasedReportPage extends Error {
  constructor() { super('Invalid released report page'); }
}

// The API pages by strictly increasing report UUID, with one card per learner/year/term.
export function parseReleasedReportPage(value: unknown, after?: string): FamilyReportSummary[] {
  const validated = z.array(familyReportSummary).max(FAMILY_REPORT_PAGE + 1).safeParse(value);
  if (!validated.success) throw new InvalidReleasedReportPage();
  const scopes = new Set<string>();
  let prior = after?.toLowerCase();
  for (const row of validated.data) {
    const cursor = row.cursor.toLowerCase();
    const scope = row.yearId.toLowerCase() + ':' + row.termId.toLowerCase();
    if ((prior !== undefined && cursor <= prior) || scopes.has(scope)) throw new InvalidReleasedReportPage();
    prior = cursor;
    scopes.add(scope);
  }
  return validated.data;
}

export function matchesReleasedSummary(summary: FamilyReportSummary, report: FamilyReportCard) {
  return report.version === summary.version && report.termLabel === summary.termLabel && report.templateLabel === summary.templateLabel;
}
// Match the existing database's after-exclusive UUID order, including the lookahead.
export function orderedLinkedReportChildren(rows: readonly {studentId:string}[], after?: string) {
  let previous = after?.toLowerCase();
  for (const {studentId} of rows) {
    const id = studentId.toLowerCase();
    if (previous !== undefined && id <= previous) return false;
    previous = id;
  }
  return true;
}

export function familyReportUrl(schoolId: string, values: FamilyReportQuery = {}) {
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(values)) if (value !== undefined) params.set(key, String(value));
  return '/workspace/' + schoolId + '/my-report-cards' + (params.size ? '?' + params : '');
}
