import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { releasedExamResultSchema } from './personal-exam-result-contracts';

export async function releasedExamResult(token: string, school: string, exam: string, child?: string) {
  const base = '/api/v1/schools/' + z.uuid().parse(school) + '/my-exams/' + z.uuid().parse(exam);
  const path = child ? base + '/children/' + z.uuid().parse(child) + '/result' : base + '/result';
  try {
    return releasedExamResultSchema.parse(await (await response(path, token)).json());
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 404) return null;
    throw cause;
  }
}
