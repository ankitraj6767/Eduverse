import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { PERSONAL_EXAM_PAGE, personalExam } from './personal-exam-contracts';

async function list(token: string, school: string, limit: number, after?: string) {
  const query = new URLSearchParams({ limit: String(limit), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/my-exams?' + query;
  return z.array(personalExam).max(limit).parse(await (await response(path, token)).json());
}
export async function personalExams(token: string, school: string, after?: string) {
  return list(token, school, PERSONAL_EXAM_PAGE + 1, after);
}
export async function personalExamsAvailable(token: string, school: string) {
  return list(token, school, 1).then(() => true).catch(() => false);
}
