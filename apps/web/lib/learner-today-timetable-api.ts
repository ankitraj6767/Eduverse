import 'server-only';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
import {learnerDayDate} from './learner-day-timetable';
import {regularId} from './own-regular-timetable';
import {z} from 'zod';
const MAX_BYTES=524_288;
const invalid=()=>Error('Unverified learner Today');
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);

export function parseLearnerTodayJson(raw:string):unknown{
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

async function readWire(reply:Response,bound=MAX_BYTES){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||(coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>bound))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();
  if(!reader)throw invalid();
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>bound)throw invalid();text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return parseLearnerTodayJson(text+decoder.decode());
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}


const id=z.string().length(36).refine(regularId);
const clock=z.string().length(5).regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/);
const day=z.string().refine(learnerDayDate);
const period=z.strictObject({id,subjectCode:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/u),
 subjectLabel:z.string().min(1).max(100).refine(v=>v.trim().length>0),startsAt:clock,endsAt:clock}).refine(p=>p.startsAt<p.endsAt);
export const learnerTodayResult=z.strictObject({schoolId:id,on:day,yearId:id,classId:id,termId:id,regularPeriods:z.array(period).max(500)})
 .refine(v=>new Set(v.regularPeriods.map(p=>p.id)).size===v.regularPeriods.length&&
  v.regularPeriods.map(p=>p.startsAt+p.endsAt+p.id).every((key,i,keys)=>!i||keys[i-1]<key));
export type LearnerTodayResult=z.output<typeof learnerTodayResult>;
export async function currentLearnerTodayAuthority(token:string,schoolId:string){
 if(!id.safeParse(schoolId).success||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===schoolId);
 if(!school)return null;
 try{
  const own=z.strictObject({displayName:z.string().min(1).max(160).refine(s=>s.trim().length>0)})
   .parse(await readWire(await response('/api/v1/schools/'+schoolId+'/my-student',token),4096));
  if(await sessionToken()!==token)return null;
  return {school,own};
 }catch(error){if(error instanceof ApiError&&[403,404].includes(error.status))return null;throw error;}
}
export async function readLearnerToday(token:string,schoolId:string){
 if(!id.safeParse(schoolId).success||await sessionToken()!==token)throw invalid();
 const value=learnerTodayResult.parse(await readWire(await response('/api/v1/schools/'+schoolId+'/my-timetable/day/today',token)));
 if(value.schoolId!==schoolId||await sessionToken()!==token)throw invalid();
 return value;
}
