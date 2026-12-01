import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { EXAM_PAGE_SIZE, staffExamSchema, type ExamChange, type NewExam } from './exam-contracts';

const school = (id: string) => '/api/v1/schools/' + z.uuid().parse(id);
const staffRoot = (id: string) => school(id) + '/exam-sessions';
const page = (after?: string) => '?' + new URLSearchParams({ limit: String(EXAM_PAGE_SIZE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });

export async function staffExams(token: string, schoolId: string, after?: string) {
  return z.array(staffExamSchema).max(EXAM_PAGE_SIZE + 1).parse(await (await response(staffRoot(schoolId) + page(after), token)).json());
}
export async function verifyExamCalendar(token: string, schoolId: string) {
  const result = await response(staffRoot(schoolId) + '?limit=1', token);
  z.array(staffExamSchema).max(1).parse(await result.json());
}
export async function createExam(token: string, schoolId: string, body: NewExam) {
  const result = await response(staffRoot(schoolId), token, body, 'POST');
  const row = staffExamSchema.parse(await result.json());
  if (result.status !== 201 || row.state !== 'DRAFT' || row.revision !== 0 || row.yearId !== body.yearId ||
      row.termId !== body.termId || row.classId !== body.classId || row.subjectId !== body.subjectId ||
      row.examOn !== body.examOn || row.startsAt !== body.startsAt || row.endsAt !== body.endsAt)
    throw new Error('Unexpected exam draft state');
  return row;
}
export async function changeExam(token: string, schoolId: string, examId: string, body: ExamChange) {
  const path = staffRoot(schoolId) + '/' + z.uuid().parse(examId) + '/state';
  const row = staffExamSchema.parse(await (await response(path, token, body, 'PUT')).json());
  if (row.id !== examId || row.state !== body.state || row.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected exam revision');
  return row;
}
