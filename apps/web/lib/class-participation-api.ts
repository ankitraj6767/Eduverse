import 'server-only';
import {memberships,response} from './api';
import {assignedClasses} from './assigned-class-api';
import {sessionToken} from './auth';
import {activityDayResult} from './class-activity-contracts';
import {parseHistoryJson} from './class-activity-history-api';
import {canReadParticipation,participationScope,rosterPageSize,schoolToday,verifiedParticipationRoster,type ParticipationScope} from './class-participation-contracts';

const invalid=()=>Error('Participation evidence could not be verified');
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
async function readWire(reply:Response,max=16*1024){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>directives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
    (coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>max))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();if(!reader)throw invalid();
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>max)throw invalid();text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return text+decoder.decode();
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
const classPath=(s:ParticipationScope)=>'/api/v1/schools/'+s.schoolId+'/academic-years/'+s.yearId+'/classes/'+s.classId;
async function authority(token:string,s:ParticipationScope){
  if(await sessionToken()!==token)throw invalid();
  const schools=await memberships(token,{requireCompleteResponse:true});
  if(await sessionToken()!==token||schools.length>400||new Set(schools.map(v=>v.id)).size!==schools.length)throw invalid();
  const school=schools.find(v=>v.id===s.schoolId);
  if(!school||!canReadParticipation(school.permissions))throw invalid();
  const assigned=await assignedClasses(token,s.schoolId,{requireCompleteResponse:true});
  if(await sessionToken()!==token||new Set(assigned.map(v=>v.yearId+'/'+v.classId)).size!==assigned.length)throw invalid();
  const group=assigned.find(v=>v.yearId===s.yearId&&v.classId===s.classId);
  if(!group||s.day<group.startsOn||s.day>group.endsOn)throw invalid();
  return {school,group};
}
async function proof(token:string,s:ParticipationScope,after:string){
  const before=await authority(token,s);
  const day=activityDayResult.parse(parseHistoryJson(await readWire(await response(classPath(s)+'/activity-log/'+s.day,token))));
  if(day.day!==s.day||schoolToday(day.timezone)!==s.day||!day.categories.includes(s.category)||await sessionToken()!==token)throw invalid();
  const rows=verifiedParticipationRoster(parseHistoryJson(await readWire(await response(classPath(s)+'/students?'+
    new URLSearchParams({after,limit:String(rosterPageSize+1)}),token))),after);
  const current=await authority(token,s);
  if(schoolToday(day.timezone)!==s.day||before.group.startsOn!==current.group.startsOn||before.group.endsOn!==current.group.endsOn)throw invalid();
  return {school:current.school,group:current.group,timezone:day.timezone,rows};
}
/** Exact private read only. No mutation or broad roster scan. */
export async function readParticipationPage(token:string,raw:ParticipationScope,after:string,student?:string){
  const s=participationScope.parse(raw);
  const current=await proof(token,s,after);
  if(student===undefined)return {kind:'roster' as const,...current};
  const chosen=current.rows.slice(0,rosterPageSize).find(v=>v.id===student);
  if(!chosen)throw invalid();
  const markerPath=classPath(s)+'/activity-log/'+s.day+'/'+s.category+'/students/'+chosen.id+'/participation';
  const wire=await readWire(await response(markerPath,token),256);
  const match=/^[ \t\r\n]*\{[ \t\r\n]*"recorded"[ \t\r\n]*:[ \t\r\n]*(true|false)[ \t\r\n]*\}[ \t\r\n]*$/.exec(wire);
  if(!match)throw invalid();
  const rechecked=await proof(token,s,after);
  const row=rechecked.rows.slice(0,rosterPageSize).find(v=>v.id===chosen.id);
  if(!row||row.studentNumber!==chosen.studentNumber||row.displayName!==chosen.displayName||
    rechecked.timezone!==current.timezone||await sessionToken()!==token)throw invalid();
  return {kind:'marker' as const,school:rechecked.school,group:rechecked.group,timezone:rechecked.timezone,
    student:row,recorded:match[1]==='true'};
}
