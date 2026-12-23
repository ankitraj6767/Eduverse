import 'server-only';
import { z } from 'zod';
import { memberships, response } from './api';
import { readExactHomeworkWire } from './homework-item-wire';
import {
  familyHomeworkSchema, HOMEWORK_MANAGE, HOMEWORK_PAGE, homeworkOptionsSchema, homeworkSchema, homeworkScopeSchema,
  exactHomeworkIdSchema, exactHomeworkScopeSchema, exactHomeworkItemSchema,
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
function itemPath(scope:HomeworkScope,id:string){
  return classPath(exactHomeworkScopeSchema.parse(scope))+'/homework/'+exactHomeworkIdSchema.parse(id);
}
export async function exactClassHomework(token:string,scope:HomeworkScope,id:string){
  const target=exactHomeworkIdSchema.parse(id);
  const row=exactHomeworkItemSchema.parse(await readExactHomeworkWire(await response(itemPath(scope,target),token)));
  if(row.id!==target)throw Error('Unexpected exact homework item');
  return row;
}
// Reprove the exact current manager and class capability, including the
// same bearer after each awaited authority request. No broader list read.
export async function currentHomeworkManager(token:string,scope:HomeworkScope,readSession:()=>Promise<string|null|undefined>){
  if(await readSession()!==token)return null;
  const exact=exactHomeworkScopeSchema.parse(scope),rows=await memberships(token,{requireCompleteResponse:true});
  if(await readSession()!==token||new Set(rows.map(row=>row.id)).size!==rows.length)return null;
  const school=rows.find(row=>row.id===exact.schoolId);
  if(!school?.permissions.includes(HOMEWORK_MANAGE))return null;
  const options=await homeworkOptions(token,exact,{complete:true});
  if(!options.canManage||await readSession()!==token)return null;
  return school;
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
  const request=await response(itemPath(scope,id) + '/publication',token,body,'PUT');
  const record=exactHomeworkItemSchema.parse(await readExactHomeworkWire(request));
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
