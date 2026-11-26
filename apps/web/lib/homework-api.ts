import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  familyHomeworkSchema, HOMEWORK_PAGE, homeworkOptionsSchema, homeworkSchema, homeworkScopeSchema,
  type HomeworkPublication, type HomeworkScope, type NewHomework,
} from './homework-contracts';

const schoolPath = (school: string) => '/api/v1/schools/' + z.uuid().parse(school);
function classPath(value: HomeworkScope) {
  const { schoolId, yearId, classId } = homeworkScopeSchema.parse(value);
  return schoolPath(schoolId) + '/academic-years/' + yearId + '/classes/' + classId;
}
function paging(after?: string) {
  return '?' + new URLSearchParams({ limit: String(HOMEWORK_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
}
export async function homeworkOptions(token: string, scope: HomeworkScope) {
  return homeworkOptionsSchema.parse(await (await response(classPath(scope) + '/homework-options', token)).json());
}
export async function classHomework(token: string, scope: HomeworkScope, after?: string) {
  return z.array(homeworkSchema).max(HOMEWORK_PAGE + 1)
    .parse(await (await response(classPath(scope) + '/homework' + paging(after), token)).json());
}
export async function createHomework(token: string, scope: HomeworkScope, body: NewHomework) {
  const record = homeworkSchema.parse(await (await response(classPath(scope) + '/homework', token, body, 'POST')).json());
  if (record.published || record.revision !== 0 || record.termId !== body.termId || record.subjectId !== body.subjectId)
    throw new Error('Unexpected homework draft');
  return record;
}
export async function publishHomework(token: string, scope: HomeworkScope, { id, ...body }: HomeworkPublication) {
  const record = homeworkSchema.parse(await (await response(classPath(scope) + '/homework/' + z.uuid().parse(id) + '/publication', token, body, 'PUT')).json());
  if (record.id !== id || record.published !== body.published || record.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected homework revision');
  return record;
}
export async function familyHomework(token: string, school: string, after?: string) {
  return z.array(familyHomeworkSchema).max(HOMEWORK_PAGE + 1)
    .parse(await (await response(schoolPath(school) + '/my-homework' + paging(after), token)).json());
}
