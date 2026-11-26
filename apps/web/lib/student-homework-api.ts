import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { HOMEWORK_PAGE } from './homework-contracts';
import { ownHomeworkAnswerSchema, ownHomeworkSchema, ownStudentSchema, type OwnHomeworkAnswerInput } from './student-homework-contracts';

const path = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
const answerPath = (school: string, work: string) => path(school) + '/my-student-homework/' + z.uuid().parse(work) + '/submission';

export async function ownStudent(token: string, school: string) {
  return ownStudentSchema.parse(await (await response(path(school) + '/my-student', token)).json());
}
export async function ownHomework(token: string, school: string, after?: string) {
  const query = new URLSearchParams({ limit: String(HOMEWORK_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  return z.array(ownHomeworkSchema).max(HOMEWORK_PAGE + 1)
    .parse(await (await response(path(school) + '/my-student-homework?' + query, token)).json());
}
export async function ownHomeworkAnswer(token: string, school: string, work: string) {
  return ownHomeworkAnswerSchema.parse(await (await response(answerPath(school, work), token)).json());
}
export async function saveOwnHomeworkAnswer(token: string, school: string, work: string, input: OwnHomeworkAnswerInput) {
  const saved = ownHomeworkAnswerSchema.parse(await (await response(answerPath(school, work), token, input, 'PUT')).json());
  if (saved.revision !== input.expectedRevision + 1) throw new Error('Unexpected submission revision');
  return saved;
}
