import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import {
  MARK_PAGE, markRosterRowSchema, markSessionSchema, policySchema, staffMarkSchema, markRosterCapabilitySchema, type MarkRosterMode,
  type MarkInput, type MarkTransition, type StaffMark,
} from './exam-mark-contracts';

const school = (id: string) => '/api/v1/schools/' + z.uuid().parse(id);
const exam = (schoolId: string, examId: string) => school(schoolId) + '/exam-sessions/' + z.uuid().parse(examId);
const mark = (schoolId: string, examId: string, studentId: string) => exam(schoolId, examId) + '/students/' + z.uuid().parse(studentId) + '/mark';
const page = (after?: string) => '?' + new URLSearchParams({ limit: String(MARK_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });

export class IncompleteExamMarkRead extends Error {}

const isJsonMarkResponse = (result: Response) =>
  result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() === 'application/json';

async function completeMarkRead(result: Response, requireJson = false) {
  if(result.status!==200||result.headers.has('Content-Range')||(requireJson&&!isJsonMarkResponse(result))){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteExamMarkRead('Incomplete exact examination mark read');
  }
  return result.json();
}
export async function markSessions(token: string, schoolId: string, after?: string) {
  const rows=z.array(markSessionSchema).max(MARK_PAGE+1)
    .parse(await completeMarkRead(await response(school(schoolId)+'/exam-mark-sessions'+page(after),token)));
  let previous=after?.toLowerCase();
  for(const row of rows){
    const current=row.id.toLowerCase();
    if(previous!==undefined&&current<=previous)throw new IncompleteExamMarkRead('Unexpected examination sessions page order');
    previous=current;
  }
  return rows;
}
export async function markRoster(token: string, schoolId: string, examId: string, after?: string) {
  const rows = z.array(markRosterRowSchema).max(MARK_PAGE + 1)
    .parse(await completeMarkRead(await response(exam(schoolId, examId) + '/mark-roster' + page(after), token)));
  // PostgreSQL's UUID keyset is ascending and exclusive, including lookahead.
  let previous = after?.toLowerCase();
  for (const row of rows) {
    const current = row.studentId.toLowerCase();
    if (previous !== undefined && current <= previous) throw new Error('Unexpected examination roster page order');
    previous = current;
  }
  return rows;
}
// These new private route replies are closed and bounded. Reject malformed
// UTF-8, duplicate members (including escaped keys), partial/cacheable
// replies and unknown fields before choosing any roster mode.
async function splitPrivateJson(result:Response, maximum:number):Promise<unknown>{
  const mime=result.headers.get('content-type')?.trim()??'';
  const directives=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase())??[];
  const distinct=new Set(directives),allowed=['private','no-store','no-cache','max-age=0','must-revalidate'];
  const age=result.headers.get('age'),length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=!encoding||encoding==='identity';
  // Fetch decodes supported transfer encodings; compare declared bytes only
  // for identity responses, and always bound the decoded body itself.
  if(result.status!==200||result.redirected||result.headers.has('content-range')||
      !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)||
      !distinct.has('no-store')||distinct.size!==directives.length||directives.some(value=>!allowed.includes(value))||
      (age!==null&&age!=='0')||(encoding!==undefined&&!['identity','gzip','br','deflate'].includes(encoding))||
      (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>maximum))){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteExamMarkRead('Incomplete private roster capability or page');
  }
  const reader=result.body?.getReader();
  if(!reader)throw new IncompleteExamMarkRead('Missing private roster body');
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    let bytes=0,raw='';
    for(;;){
      const next=await reader.read();
      if(next.done)break;
      bytes+=next.value.byteLength;
      if(bytes>maximum)throw Error('Oversized private roster body');
      raw+=decoder.decode(next.value,{stream:true});
    }
    raw+=decoder.decode();
    if(identity&&length!==null&&bytes!==Number(length))throw Error('Incomplete private roster body');
    const groups:(Set<string>|null)[]=[];
    let previous='';
    for(const [token] of raw.matchAll(/"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:]/g)){
      if(token==='{'||token==='['){
        if(groups.length>=2)throw Error('Unexpected roster structure');
        groups.push(token==='{'?new Set():null);
      }else if(token==='}'||token===']'){
        if(!groups.length)throw Error('Unexpected roster structure');
        groups.pop();
      }else if(token===':'){
        const keys=groups.at(-1);
        if(!keys||!previous.startsWith('"'))throw Error('Unexpected roster member');
        const key=JSON.parse(previous) as string;
        if(keys.has(key))throw Error('Duplicate roster member');
        keys.add(key);
      }
      previous=token;
    }
    return JSON.parse(raw) as unknown;
  }catch{throw new IncompleteExamMarkRead('Malformed private roster capability or page');}
  finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function markRosterMode(token:string,schoolId:string,examId:string){
  const body=await splitPrivateJson(await response(exam(schoolId,examId)+'/mark-roster-mode',token),1024);
  const value=markRosterCapabilitySchema.safeParse(body);
  if(!value.success||value.data.schoolId!==schoolId||value.data.examId!==examId)
    throw new IncompleteExamMarkRead('Unexpected exact roster capability');
  return value.data;
}
export function rosterModeAvailable(capability:Awaited<ReturnType<typeof markRosterMode>>,mode?:MarkRosterMode){
  return mode===undefined?capability.mode==='LEGACY':
    capability.mode==='SPLIT'&&(mode==='first'?capability.firstAvailable:capability.recordedAvailable);
}
export async function qualifiedMarkRoster(token:string,schoolId:string,examId:string,after?:string,mode?:MarkRosterMode){
  const before=await markRosterMode(token,schoolId,examId);
  if(!rosterModeAvailable(before,mode))throw new IncompleteExamMarkRead('Exact roster mode unavailable');
  let rows:Awaited<ReturnType<typeof markRoster>>;
  if(mode===undefined)rows=await markRoster(token,schoolId,examId,after);
  else {
    const path=mode==='first'?'/first-mark-candidates':'/recorded-mark-roster';
    const body=await splitPrivateJson(await response(exam(schoolId,examId)+path+page(after),token),32768);
    const parsed=z.array(markRosterRowSchema.strict()).max(MARK_PAGE+1).safeParse(body);
    if(!parsed.success)throw new IncompleteExamMarkRead('Invalid exact roster page');
    rows=parsed.data;
    let previous=after?.toLowerCase();
    for(const row of rows){
      const current=row.studentId.toLowerCase();
      if(previous!==undefined&&current<=previous)throw new IncompleteExamMarkRead('Unexpected exact roster page order');
      previous=current;
    }
  }
  const afterMode=await markRosterMode(token,schoolId,examId);
  if(!rosterModeAvailable(afterMode,mode)||afterMode.mode!==before.mode)
    throw new IncompleteExamMarkRead('Exact roster mode changed');
  return rows;
}
export async function currentExamMark(token: string, schoolId: string, examId: string, studentId: string) {
  let result: Response;
  try { result = await response(mark(schoolId, examId, studentId), token); }
  catch (cause) { if (cause instanceof ApiError && cause.status === 404) return null; throw cause; }
  let body: unknown;
  try { body = await completeMarkRead(result, true); }
  catch (cause) {
    if (cause instanceof SyntaxError) throw new IncompleteExamMarkRead('Malformed examination mark response');
    // Fetch can succeed at the headers and still fail while receiving this exact mark.
    if ((cause instanceof TypeError && cause.message === 'terminated') ||
        (cause instanceof DOMException && cause.name === 'AbortError'))
      throw new IncompleteExamMarkRead('Interrupted examination mark response');
    throw cause;
  }
  const parsed = staffMarkSchema.safeParse(body);
  if (!parsed.success) throw new IncompleteExamMarkRead('Invalid examination mark response');
  return parsed.data;
}
export async function createMarkPolicy(token: string, schoolId: string, examId: string, maximumPoints: number, gradingScaleId: string | null) {
  const chosen = gradingScaleId === null ? null : z.uuid().parse(gradingScaleId);
  const answer = await response(exam(schoolId, examId) + '/mark-policy', token, {
    maximumPoints, ...(chosen === null ? {} : { gradingScaleId: chosen }),
  }, 'POST');
  const result = policySchema.parse(await answer.json());
  if (answer.status !== 201 || result.maximumPoints !== maximumPoints || (result.gradingScaleId ?? null) !== chosen)
    throw new Error('Unexpected examination mark policy');
  return result;
}
export async function saveExamMark(token: string, schoolId: string, examId: string, studentId: string, input: MarkInput) {
  const receipt = await response(mark(schoolId, examId, studentId), token, input, 'PUT');
  // A queued or partial reply does not prove this private version was recorded.
  if (receipt.status !== 200 || receipt.headers.has('Content-Range') ||
      receipt.headers.get('Content-Type')?.includes(',') || !isJsonMarkResponse(receipt)) {
    void receipt.body?.cancel().catch(() => {});
    throw new Error('Incomplete examination mark recording receipt');
  }
  const result = staffMarkSchema.parse(await receipt.json());
  if (result.revision !== input.expectedRevision + 1 || result.status !== input.status || result.points !== input.points ||
      result.approvedVersion !== null || result.releasedVersion === result.version ||
      (input.expectedRevision === 0 && result.releasedVersion !== null))
    throw new Error('Unexpected saved examination mark');
  return result;
}
export async function transitionExamMark(token: string, schoolId: string, examId: string, studentId: string, input: MarkTransition,
  previous?: StaffMark) {
  if (input.action === 'APPROVE' && (!previous || previous.revision !== input.expectedRevision ||
      previous.version !== input.version || previous.approvedVersion !== null)) throw new Error('Expected exact mark before approval');
  if (input.action === 'RELEASE' && (!previous || previous.revision !== input.expectedRevision ||
      previous.version !== input.version || previous.approvedVersion !== input.version || previous.releasedVersion === input.version))
    throw new Error('Expected exact approved mark before release');
  const receipt = await response(mark(schoolId, examId, studentId) + '/state', token, input, 'PUT');
  if (receipt.status !== 200 || receipt.headers.has('Content-Range') ||
      ((input.action === 'APPROVE' || input.action === 'RELEASE') && !isJsonMarkResponse(receipt))) {
    void receipt.body?.cancel().catch(() => {});
    throw new Error(input.action==='WITHDRAW'?'Incomplete examination mark withdrawal receipt':'Incomplete examination mark decision receipt');
  }
  const result = staffMarkSchema.parse(await receipt.json());
  if (result.revision !== input.expectedRevision + 1 ||
      (input.action === 'APPROVE' && (!previous || result.approvedVersion !== input.version ||
        result.releasedVersion !== previous.releasedVersion || result.status !== previous.status ||
        result.points !== previous.points || result.maximumPoints !== previous.maximumPoints)) ||
      (input.action === 'RELEASE' && (!previous || result.version !== input.version || result.approvedVersion !== input.version ||
        result.releasedVersion !== input.version || result.status !== previous.status || result.points !== previous.points ||
        result.maximumPoints !== previous.maximumPoints)) ||
      (input.action === 'WITHDRAW' && result.releasedVersion !== null)) throw new Error('Unexpected examination mark transition');
  return result;
}
