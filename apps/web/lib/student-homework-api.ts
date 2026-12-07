import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { HOMEWORK_PAGE } from './homework-contracts';
import { ownHomeworkAnswerSchema, ownHomeworkSchema, ownStudentSchema, type OwnHomeworkAnswerInput } from './student-homework-contracts';

const path = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const answerPath = (school: string, work: string) => path(school) + '/my-student-homework/' + z.uuid().parse(work) + '/submission';

export async function ownStudent(token: string, school: string) {
  return ownStudentSchema.parse(await (await response(path(school) + '/my-student', token)).json());
}
export async function ownHomework(token: string, school: string, after?: string) {
  const query = new URLSearchParams({ limit: String(HOMEWORK_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(path(school) + '/my-student-homework?' + query, token);
  // A partial or accepted list is not evidence for assignment status or an exact selection.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  return z.array(ownHomeworkSchema).max(HOMEWORK_PAGE + 1).parse(await result.json());
}

export function isOrderedOwnHomeworkPage(rows: readonly { id: string }[], after?: string) {
  // Include the lookahead row in the native strictly ascending UUID keyset.
  return rows.every((row, index) => row.id.toLowerCase() > (rows[index - 1]?.id ?? after ?? '').toLowerCase());
}
export async function ownHomeworkAnswer(token: string, school: string, work: string) {
  const result = await response(answerPath(school, work), token);
  // This exact saved-answer read is synchronous. Do not open an editor or
  // feedback link from an accepted or partial response that merely parses.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  return ownHomeworkAnswerSchema.parse(await result.json());
}
// Match the producer's String.strip() (Java Character.isWhitespace) after the web input's trim.
const producerEdgeWhitespace = /^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/g;

export async function saveOwnHomeworkAnswer(token: string, school: string, work: string, input: OwnHomeworkAnswerInput) {
  const result = await response(answerPath(school, work), token, input, 'PUT');
  if (result.status !== 200) {
    await result.body?.cancel().catch(() => {});
    throw new Error('Unexpected homework submission receipt');
  }
  const saved = ownHomeworkAnswerSchema.parse(await result.json());
  if (saved.revision !== input.expectedRevision + 1 || saved.answer !== input.answer.replace(producerEdgeWhitespace, ''))
    throw new Error('Unexpected homework submission receipt');
  return saved;
}
