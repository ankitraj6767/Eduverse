import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { homeworkCursorBefore } from './homework-saved-draft';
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
async function completeHomeworkResponse(reply:Response,status:number){
  if(reply.status!==status||reply.headers.has('Content-Range')){
    void reply.body?.cancel().catch(()=>{});
    throw new Error('Incomplete class homework response');
  }
  return reply.json();
}
export async function homeworkOptions(token: string, scope: HomeworkScope,{complete=false}:{complete?:boolean}={}) {
  const reply=await response(classPath(scope) + '/homework-options', token);
  return homeworkOptionsSchema.parse(await (complete?completeHomeworkResponse(reply,200):reply.json()));
}
export async function exactSavedClassHomework(token:string,scope:HomeworkScope,id:string){
  const target=z.uuid().parse(id), lower=homeworkCursorBefore(target);
  if(!lower)return null; // Never fall back to a broad or unanchored directory.
  const path=classPath(scope)+'/homework?'+new URLSearchParams({limit:'1',after:lower});
  const rows=z.array(homeworkSchema).max(1).parse(await completeHomeworkResponse(await response(path,token),200));
  return rows[0]?.id===target?rows[0]:null;
}
export class InvalidStaffHomeworkPage extends Error {
  constructor() { super('Unverified staff homework page'); }
}
export async function classHomework(token: string, scope: HomeworkScope, after?: string) {
  const result = await response(classPath(scope) + '/homework' + paging(after), token);
  const media = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new InvalidStaffHomeworkPage();
  }
  const rows = z.array(homeworkSchema).max(HOMEWORK_PAGE + 1).parse(await result.json());
  // PostgreSQL UUID order is the order of canonical hex. Verify the lookahead as well.
  let previous = after?.toLowerCase();
  for (const row of rows) {
    const key = row.id.toLowerCase();
    if (previous !== undefined && key <= previous) throw new InvalidStaffHomeworkPage();
    previous = key;
  }
  return rows;
}
// The canonical Java producer strips Character.isWhitespace at the edges
// after the Web input's own trim. Compare the same normalized stored text.
const javaEdgeWhitespace=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/g;
const storedText=(value:string)=>value.replace(javaEdgeWhitespace,'').trim();
export async function createHomework(token: string, scope: HomeworkScope, body: NewHomework) {
  const responseBody=await completeHomeworkResponse(await response(classPath(scope) + '/homework', token, body, 'POST'),201);
  const record=homeworkSchema.parse(responseBody);
  if (record.published || record.revision !== 0 || record.termId !== body.termId || record.subjectId !== body.subjectId||
    record.title!==storedText(body.title)||record.instructions!==storedText(body.instructions)||record.dueOn!==body.dueOn)
    throw new Error('Unexpected homework draft');
  return record;
}
export async function publishHomework(token: string, scope: HomeworkScope, { id, ...body }: HomeworkPublication) {
  const request=await response(classPath(scope) + '/homework/' + z.uuid().parse(id) + '/publication',token,body,'PUT');
  const record=homeworkSchema.parse(await completeHomeworkResponse(request,200));
  if (record.id !== id || record.published !== body.published || record.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected homework revision');
  return record;
}
export class InvalidFamilyHomeworkPage extends Error {
  constructor() { super('Invalid family homework page'); }
}

export async function familyHomework(token: string, school: string, after?: string) {
  const result = await response(schoolPath(school) + '/my-homework' + paging(after), token);
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new InvalidFamilyHomeworkPage();
  }
  const body: unknown = await result.json().catch((error: unknown) => {
    if (error instanceof SyntaxError) throw new InvalidFamilyHomeworkPage();
    throw error;
  });
  const rows = z.array(familyHomeworkSchema).max(HOMEWORK_PAGE + 1).safeParse(body);
  if (!rows.success) throw new InvalidFamilyHomeworkPage();
  // PostgreSQL orders UUID bytes; canonical UUID text has the same order.
  // Check the lookahead too: it controls whether the page advertises a next link.
  let previous = after?.toLowerCase();
  for (const row of rows.data) {
    const id = row.id.toLowerCase();
    if (previous !== undefined && id <= previous) throw new InvalidFamilyHomeworkPage();
    previous = id;
  }
  return rows.data;
}
