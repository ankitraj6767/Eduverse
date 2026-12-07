import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { PERSONAL_EXAM_PAGE, personalExam } from './personal-exam-contracts';

async function list(token: string, school: string, limit: number, after?: string) {
  const query = new URLSearchParams({ limit: String(limit), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/my-exams?' + query;
  const result = await response(path, token);
  const media = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || result.headers.has('content-range') || media !== 'application/json') {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  let input: unknown;
  try {
    input = await result.json();
  } catch (error) {
    if (error instanceof SyntaxError) throw new ApiError(502);
    throw error;
  }
  const parsed = z.array(personalExam).max(limit).safeParse(input);
  if (!parsed.success) throw new ApiError(502);

  // PostgreSQL orders the UUID bytes, not the displayed date. Verify even the
  // lookahead before using this page to reveal a session or open its result.
  let previous = after?.toLowerCase();
  for (const exam of parsed.data) {
    const id = exam.id.toLowerCase();
    if (previous !== undefined && id <= previous) throw new ApiError(502);
    previous = id;
  }
  return parsed.data;
}
export async function personalExams(token: string, school: string, after?: string) {
  return list(token, school, PERSONAL_EXAM_PAGE + 1, after);
}
export async function personalExamsAvailable(token: string, school: string) {
  return list(token, school, 1).then(() => true).catch(() => false);
}
