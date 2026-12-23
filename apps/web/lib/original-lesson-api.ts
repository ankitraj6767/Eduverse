import 'server-only';
import {ApiError,memberships,response} from './api';
import {assignedClasses} from './assigned-class-api';
import {sessionToken} from './auth';
import {LESSON_ASSIGNED,lessonContext,lessonPlan,lessonReceipt,lessonPlanInput,lessonClock,type LessonDatedScope,type LessonClock,type LessonPlanInput} from './dated-lesson-plan-contracts';
import {exactOriginalPeriod,originalId} from './original-lesson-ticket';
const MAX_BYTES=16_384;
const invalid=()=>Error('Unverified original lesson plan');
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
// An older native deployment accepts the GET query but ignores it on PUT.
// Only a successful context or write from the upgraded original-only service
// carries this exact scope marker. A combined duplicate header is not equal.
const originalWriteScope='X-Eduverse-Lesson-Write-Scope';
function requireOriginalWriteScope(reply:Response){
 if(reply.headers.get(originalWriteScope)!=='original-v1'){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 return reply;
}

export function parseOriginalLessonJson(raw:string):unknown{
  if(new TextEncoder().encode(raw).byteLength>MAX_BYTES)throw invalid();
  const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
  for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
    if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
    if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
    if(token[0][0]!=='"'){
      if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
      continue;
    }
    property.lastIndex=token.index+token[0].length;
    if(property.test(raw)){const name:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(name))throw invalid();set.add(name);}
  }
  return JSON.parse(raw);
}

async function readWire(reply:Response){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||(coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>MAX_BYTES))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();
  if(!reader)throw invalid();
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_BYTES)throw invalid();text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return parseOriginalLessonJson(text+decoder.decode());
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}


type Scope={school:string;year:string;cls:string};
export async function currentOriginalLessonAuthority(token:string,scope:Scope){
 if(![scope.school,scope.year,scope.cls].every(originalId)||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===scope.school);
 if(!school?.permissions.includes(LESSON_ASSIGNED))return null;
 const rows=await assignedClasses(token,scope.school,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(rows.map(r=>r.yearId+'/'+r.classId)).size!==rows.length)return null;
 const assignment=rows.find(r=>r.yearId===scope.year&&r.classId===scope.cls);
 return assignment?{school,assignment}:null;
}
function path(scope:LessonDatedScope,context=false){
 if(!exactOriginalPeriod(scope))throw invalid();
 const {school,year,cls,term,period,lessonOn}=scope;
 return '/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/terms/'+term+'/timetable/'+period+'/lesson-plans/'+lessonOn
  +(context?'/context':'')+'?originalAssignmentOnly=true';
}
export async function getOriginalContext(token:string,scope:LessonDatedScope){
 if(await sessionToken()!==token)throw invalid();
 const value=lessonContext.parse(await readWire(requireOriginalWriteScope(await response(path(scope,true),token))));
 new Intl.DateTimeFormat('en',{timeZone:value.timezone});
 if(value.lessonOn!==scope.lessonOn||await sessionToken()!==token)throw invalid();
 return value;
}
export async function getOriginalDraft(token:string,scope:LessonDatedScope){
 if(await sessionToken()!==token)throw invalid();
 try{
  const raw=await readWire(await response(path(scope),token)),value=lessonPlan.parse(raw);
  // Native stores normalized text. Reject altered whitespace or other transformed aliases in readback.
  const record=raw as Record<string,unknown>;
  if(value.lessonOn!==scope.lessonOn||!originalId(value.snapshotId)||record.objective!==value.objective||
    record.wrapUp!==value.wrapUp||JSON.stringify(record.activities)!==JSON.stringify(value.activities)||await sessionToken()!==token)throw invalid();
  new Intl.DateTimeFormat('en',{timeZone:value.plannedTimezone});
  return value;
 }catch(error){if(error instanceof ApiError&&error.status===404&&await sessionToken()===token)return null;throw error;}
}
export async function putOriginalDraft(token:string,scope:LessonDatedScope,clock:LessonClock,text:LessonPlanInput){
 if(await sessionToken()!==token)throw invalid();
 const value=lessonReceipt.parse(await readWire(requireOriginalWriteScope(await response(path(scope),token,{...lessonClock.parse(clock),...lessonPlanInput.parse(text)},'PUT'))));
 if(!originalId(value.snapshotId)||value.revision!==clock.expectedRevision+1||await sessionToken()!==token)throw invalid();
 return value;
}
