import 'server-only';
import {memberships,response} from './api';
import {assignedClasses} from './assigned-class-api';
import {sessionToken} from './auth';
import {parseTeacherDayJson} from './own-teacher-day-api';
import {teacherDayScope,teacherDayResult,exactTeacherDay,type TeacherDayScope} from './own-teacher-day-contracts';

const MAX_BYTES=524_288;
const invalid=()=>Error('Unverified own teacher Today');
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
const id=teacherDayScope.shape.schoolId;
async function readWire(reply:Response){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
  mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
  !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||(coding!==undefined&&!encodings.has(coding))||
  (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>MAX_BYTES))||
  !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_BYTES)throw invalid();text+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
  return teacherDayResult.parse(parseTeacherDayJson(text+decoder.decode()));
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function currentTeacherTodayAuthority(token:string,scope:TeacherDayScope){
 if(!teacherDayScope.safeParse(scope).success||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||schools.some(s=>!id.safeParse(s.id).success)||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===scope.schoolId);if(!school)return null;
 const groups=await assignedClasses(token,scope.schoolId,{requireCompleteResponse:true});
 if(await sessionToken()!==token||groups.some(g=>!id.safeParse(g.yearId).success||!id.safeParse(g.classId).success)||
   new Set(groups.map(g=>g.yearId+'/'+g.classId)).size!==groups.length)return null;
 const assignment=groups.find(g=>g.yearId===scope.yearId&&g.classId===scope.classId);return assignment?{school,assignment}:null;
}
export async function readTeacherToday(token:string,raw:TeacherDayScope,assignment:{startsOn:string;endsOn:string}){
 const scope=teacherDayScope.parse(raw);
 if(await sessionToken()!==token)throw invalid();
 // The exact native server chooses school-local today; no client date or query.
 const path='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+'/terms/'+scope.termId+'/my-regular-timetable/day/today';
 const result=await readWire(await response(path,token));
 if(!exactTeacherDay(scope,result.on,result,assignment)||result.regularPeriods.some(p=>/[\p{Cc}\p{Cs}]/u.test(p.subjectLabel))||await sessionToken()!==token)throw invalid();
 return result;
}
