import 'server-only';
import {z} from 'zod';
import {ApiError,memberships} from './api';
import {sessionToken} from './auth';
import {REPORT_CARD_DRAFT} from './report-card-draft-contracts';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
export const currentReportScope=z.strictObject({schoolId:id,yearId:id,termId:id,studentId:id});
type Scope=z.output<typeof currentReportScope>;
const label=(n:number)=>z.string().min(1).max(n).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}]/u.test(v));
const date=z.iso.date().refine(v=>v.length===10&&v>='1900-01-01'&&v<='9999-12-31');
const context=z.strictObject({classId:id,classLabel:label(100),section:label(80),studentName:label(160),termLabel:label(100),startsOn:date,endsOn:date})
 .refine(v=>v.startsOn<=v.endsOn);
const version=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const amount=z.number().min(0).max(999999.99).refine(v=>Number(v.toFixed(2))===v);
const kind=z.enum(['EXAM_RESULTS','ATTENDANCE_SUMMARY','TEACHER_REMARKS','PRINCIPAL_REMARKS']);
const remark=z.string().max(1600).refine(v=>!!v.trim()&&!/[\p{Cf}\p{Cs}\x00-\x09\x0B\x0C\x0E-\x1F\x7F-\x9F]/u.test(v)).nullable();
const content=z.strictObject({studentName:label(160),classLabel:label(100),section:label(80),termLabel:label(100),templateLabel:label(120),
 sections:z.array(z.strictObject({kind,heading:label(90)})).min(1).max(4),
 exams:z.array(z.strictObject({examId:id,markVersion:version,examTitle:label(140),subjectLabel:label(100),status:z.enum(['SCORED','ABSENT','EXEMPT']),
  points:amount.nullable(),maximumPoints:amount.refine(v=>v>=0.01),gradeLabel:z.union([z.literal(''),label(80)]).nullable()})).max(100),
 attendance:z.array(z.strictObject({status:z.enum(['PRESENT','ABSENT','LATE','EXCUSED']),recordedDays:z.number().int().min(1).max(2147483647)})).max(4),
 teacherRemarks:remark,principalRemarks:remark,
}).refine(v=>{
 const kinds=new Set(v.sections.map(s=>s.kind));
 return kinds.size===v.sections.length&&new Set(v.exams.map(e=>e.examId)).size===v.exams.length&&new Set(v.attendance.map(a=>a.status)).size===v.attendance.length&&
 (!v.exams.length||kinds.has('EXAM_RESULTS'))&&(!v.attendance.length||kinds.has('ATTENDANCE_SUMMARY'))&&
 (!v.teacherRemarks||kinds.has('TEACHER_REMARKS'))&&(!v.principalRemarks||kinds.has('PRINCIPAL_REMARKS'))&&
 v.exams.every(e=>e.status==='SCORED'?e.points!==null&&e.points<=e.maximumPoints:e.points===null&&e.gradeLabel===null);
});
const draft=z.strictObject({id,templateId:id,cardRevision:version,version,content}).refine(v=>v.version===v.cardRevision);
const invalid=()=>Error('Unverified exact current report draft');
const cacheAllowed=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parseWire(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0,key='';
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());key='';continue;}
  if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();key='';continue;}
  if(token[0][0]!=='"'){
   if(key==='points'||key==='maximumPoints'){
    if(!/^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$/.test(token[0]))throw invalid();
   }else if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
   key='';continue;
  }
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){key=JSON.parse(token[0]);const set=objects.at(-1);if(!set||set.has(key))throw invalid();set.add(key);}
  else key='';
 }
 return JSON.parse(raw);
}
async function markedWire(reply:Response,maximum:number,status:200|404){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),age=h.get('age'),
  length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==status||reply.redirected||h.has('content-range')||h.get('X-Eduverse-Report-Draft-Scope')!=='current-v1'||
  !cache.includes('no-store')||!cache.every(v=>cacheAllowed.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
  (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>maximum))||
  (status===200&&!/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??''))||
  (status===404&&(coding!==undefined&&coding!=='identity'||length!==null&&length!=='0'))){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();
 if(!reader){if(status===404)return null;throw invalid();}
 try{
  let bytes=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>maximum)throw invalid();raw+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==bytes)throw invalid();
  if(status===404){if(bytes!==0)throw invalid();return null;}
  return parseWire(raw+decoder.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
async function same(token:string){if(await sessionToken()!==token)throw new ApiError(403);}
export async function currentReportDraftSchool(token:string,raw:Scope){
 const x=currentReportScope.parse(raw);await same(token);
 const schools=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(schools.some(s=>!id.safeParse(s.id).success)||new Set(schools.map(s=>s.id)).size!==schools.length)throw new ApiError(403);
 const school=schools.find(s=>s.id===x.schoolId);if(!school?.permissions.includes(REPORT_CARD_DRAFT))throw new ApiError(403);return school;
}
const path=(x:Scope)=>'/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId+'/terms/'+x.termId+'/students/'+x.studentId+'/report-card';
async function get(token:string,p:string){
 await same(token);
 const base=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
 if(!['http:','https:'].includes(base.protocol))throw invalid();
 const response=await fetch(new URL(p,base.origin),{method:'GET',headers:{Accept:'application/json',Authorization:'Bearer '+token},
  cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
 if(response.status===401||response.status===403){void response.body?.cancel().catch(()=>{});throw new ApiError(response.status);}
 return response;
}
async function readContext(token:string,x:Scope){
 const reply=await get(token,path(x)+'/context');
 if(reply.status===404){void reply.body?.cancel().catch(()=>{});throw new ApiError(404);}
 return context.parse(await markedWire(reply,8192,200));
}
export type CurrentReportObservation={kind:'recorded';version:number}|{kind:'absent'|'unavailable'};
export async function observeCurrentReportDraft(token:string,raw:Scope){
 const x=currentReportScope.parse(raw);await currentReportDraftSchool(token,x);
 const before=await readContext(token,x);
 let observed:CurrentReportObservation={kind:'unavailable'};
 try{
  const answer=await get(token,path(x));
  if(answer.status===404){await markedWire(answer,0,404);observed={kind:'absent'};}
  else {const value=draft.parse(await markedWire(answer,264*1024,200));observed={kind:'recorded',version:value.version};}
 }catch(error){if(error instanceof ApiError&&[401,403].includes(error.status))throw error;}
 await currentReportDraftSchool(token,x);
 const after=await readContext(token,x);
 const school=await currentReportDraftSchool(token,x);
 // Never return or render the private report content or context labels.
 if(JSON.stringify(before)!==JSON.stringify(after))observed={kind:'unavailable'};
 return {school,observed};
}
