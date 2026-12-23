import 'server-only';

import {z} from 'zod';
import {memberships,response} from './api';
import {sessionToken} from './auth';
import {CALENDAR_MANAGE,CALENDAR_READ,calendarDay} from './calendar-event-contracts';

const id=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/).refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const calendarRecordScope=z.strictObject({schoolId:id,eventId:id});
type Scope=z.output<typeof calendarRecordScope>;
const day=calendarDay.refine(value=>value.length===10);
const label=(maximum:number)=>z.string().min(1).max(maximum).refine(value=>value.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(value));
const row=z.strictObject({
 id,yearId:id,classId:id.nullable(),title:label(120),kind:z.enum(['EVENT','CLOSURE']),startsOn:day,endsOn:day,
 state:z.enum(['DRAFT','PUBLISHED','CANCELLED']),revision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),
 yearLabel:label(100),classLabel:label(100).nullable(),section:label(80).nullable(),
}).refine(value=>value.startsOn<=value.endsOn&&Date.parse(value.endsOn)-Date.parse(value.startsOn)<=366*86400000&&
 (value.classId===null?value.classLabel===null&&value.section===null:value.classLabel!==null&&value.section!==null));
export type CalendarRecord=z.output<typeof row>;

const invalid=()=>Error('Unverified exact private calendar record');
const MAX_BYTES=8192;
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parseWire(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>3)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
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
async function privateRecord(reply:Response){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(value=>value.trim().toLowerCase()),
  mime=h.get('content-type')??'',age=h.get('age'),length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
  !cache.every(value=>directives.has(value))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
  (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>MAX_BYTES))||
  !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let bytes=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>MAX_BYTES)throw invalid();raw+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==bytes)throw invalid();
  return row.parse(parseWire(raw+decoder.decode()));
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function currentCalendarRecordSchool(token:string,scope:Scope){
 if(!calendarRecordScope.safeParse(scope).success||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||schools.some(s=>!id.safeParse(s.id).success)||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===scope.schoolId);
 return school&&[CALENDAR_READ,CALENDAR_MANAGE].some(grant=>school.permissions.includes(grant))?school:null;
}
export async function readCalendarRecord(token:string,raw:Scope){
 const scope=calendarRecordScope.parse(raw);
 if(await sessionToken()!==token)throw invalid();
 // Known private point only. No date/cursor query or legacy list fallback.
 const value=await privateRecord(await response('/api/v1/schools/'+scope.schoolId+'/calendar-events/'+scope.eventId,token));
 if(value.id!==scope.eventId||await sessionToken()!==token)throw invalid();
 return value;
}
