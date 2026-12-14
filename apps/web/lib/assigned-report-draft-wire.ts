import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const version = revision.min(1);
const control = /[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/u;
const label = (max: number) => z.string().max(max).refine((value) => !!value.trim() && !control.test(value));
const remark = z.string().max(1600).refine((value) => !!value.trim() && !control.test(value.replace(/[\r\n]/g, ''))).nullable();
const scope = z.strictObject({schoolId: id, yearId: id, termId: id, classId: id, studentId: id});
export const assignedDraftSelection = scope.extend({cardId: id, currentDraftVersion: version, reviewRevision: revision});
export type AssignedDraftSelection = z.output<typeof assignedDraftSelection>;

const sectionKind = z.enum(['EXAM_RESULTS', 'ATTENDANCE_SUMMARY', 'TEACHER_REMARKS', 'PRINCIPAL_REMARKS']);
const attendanceStatus = z.enum(['PRESENT', 'ABSENT', 'LATE', 'EXCUSED']);
const amount = z.number().min(0).max(999999.99).refine((value) => /^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$/.test(String(value)));
const content = z.strictObject({
  templateLabel: label(120),
  sections: z.array(z.strictObject({kind: sectionKind, heading: label(90)})).min(1).max(4),
  exams: z.array(z.strictObject({
    examTitle: label(140), subjectLabel: label(100), status: z.enum(['SCORED', 'ABSENT', 'EXEMPT']),
    points: amount.nullable(), maximumPoints: amount.refine((value) => value > 0),
    gradeLabel: z.union([z.literal(''), label(80)]).nullable(),
  })).max(100),
  attendance: z.array(z.strictObject({status: attendanceStatus, recordedDays: z.number().int().min(1).max(2147483647)})).max(4),
  teacherRemarks: remark,
  principalRemarks: remark,
}).refine((value) => {
  const sections = new Set(value.sections.map((section) => section.kind));
  if (sections.size !== value.sections.length || new Set(value.attendance.map((item) => item.status)).size !== value.attendance.length)
    return false;
  if ((value.exams.length && !sections.has('EXAM_RESULTS')) || (value.attendance.length && !sections.has('ATTENDANCE_SUMMARY')) ||
      (value.teacherRemarks !== null && !sections.has('TEACHER_REMARKS')) ||
      (value.principalRemarks !== null && !sections.has('PRINCIPAL_REMARKS'))) return false;
  return value.exams.every((row) => row.status === 'SCORED'
    ? row.points !== null && row.points <= row.maximumPoints : row.points === null && row.gradeLabel === null);
});
export type AssignedDraftContent = z.output<typeof content>;
const wire = assignedDraftSelection.extend({content});

export function parseAssignedDraftContent(value: unknown, exact: AssignedDraftSelection): AssignedDraftContent | null {
  const proof = assignedDraftSelection.safeParse(exact);
  const parsed = wire.safeParse(value);
  if (!proof.success || !parsed.success) return null;
  const expected = proof.data;
  if (parsed.data.schoolId !== expected.schoolId || parsed.data.yearId !== expected.yearId ||
      parsed.data.termId !== expected.termId || parsed.data.classId !== expected.classId ||
      parsed.data.studentId !== expected.studentId || parsed.data.cardId !== expected.cardId ||
      parsed.data.currentDraftVersion !== expected.currentDraftVersion ||
      parsed.data.reviewRevision !== expected.reviewRevision) return null;
  return parsed.data.content;
}

/** Strict private JSON transport for this dedicated assigned-report workflow. */
export async function readAssignedReportJson(result: Response, maxBytes: number): Promise<unknown> {
  const policy = (result.headers.get('Cache-Control') ?? '').split(',').map((value) => value.trim().toLowerCase());
  const type = (result.headers.get('Content-Type') ?? '').trim();
  const length = result.headers.get('Content-Length');
  if (!result.body || result.status !== 200 || result.headers.has('Content-Range') ||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(type) ||
      !policy.includes('no-store') || policy.some((value) => value !== 'no-store' && value !== 'private') ||
      (length !== null && (!/^[0-9]{1,7}$/.test(length) || Number(length) > maxBytes))) {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  const reader = result.body.getReader();
  let timer: ReturnType<typeof setTimeout> | undefined;
  let finished = false;
  const decode = async () => {
    try {
      let bytes = 0, raw = '';
      const charset = new TextDecoder('utf-8', {fatal: true});
      for (;;) {
        const read = await reader.read();
        if (read.done) {
          if (length !== null && result.headers.get('Content-Encoding') === null && bytes !== Number(length)) return null;
          finished = true;
          return JSON.parse(raw + charset.decode()) as unknown;
        }
        bytes += read.value.byteLength;
        if (bytes > maxBytes) return null;
        raw += charset.decode(read.value, {stream:true});
      }
    } catch {
      return null;
    }
  };
  try {
    return await Promise.race([decode(), new Promise<null>((resolve) => { timer = setTimeout(() => resolve(null), 8_000); })]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
    if (!finished) void reader.cancel().catch(() => {});
  }
}

export async function readAssignedDraftContent(result: Response, exact: AssignedDraftSelection): Promise<AssignedDraftContent | null> {
  return parseAssignedDraftContent(await readAssignedReportJson(result, 264 * 1024), exact);
}

export function projectedAssignedDraft(raw: unknown): AssignedDraftContent | null {
  const parsed = content.safeParse(raw);
  return parsed.success ? parsed.data : null;
}
