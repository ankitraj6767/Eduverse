import 'server-only';
import {memberships,response} from './api';
import {assignedClasses} from './assigned-class-api';
import {sessionToken} from './auth';
import {recordedSummary,summaryScope,summaryApiPath,exactRecordedSummary,type SummaryScope,type SummaryWindow} from './recorded-attendance-summary-contracts';
const MAX_BYTES=16*1024;
const invalid=()=>Error('Unverified recorded attendance summary');
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);

export function parseSummaryJson(raw:string):unknown{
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
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>MAX_BYTES))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();
  if(!reader)throw invalid();
  try{
    let size=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_BYTES)throw invalid();text+=decoder.decode(value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    return recordedSummary.parse(parseSummaryJson(text+decoder.decode()));
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}


export async function currentSummaryAuthority(token:string,scope:SummaryScope){
 if(!summaryScope.safeParse(scope).success||await sessionToken()!==token)return null;
 const schools=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(schools.map(s=>s.id)).size!==schools.length)return null;
 const school=schools.find(s=>s.id===scope.schoolId);
 if(!school)return null;
 if(school.permissions.includes('attendance.read'))return {school,assignment:null};
 const groups=await assignedClasses(token,scope.schoolId,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(groups.map(g=>g.yearId+'/'+g.classId)).size!==groups.length)return null;
 const assignment=groups.find(g=>g.yearId===scope.yearId&&g.classId===scope.classId&&g.attendanceAvailable);
 return assignment?{school,assignment}:null;
}
export async function readRecordedSummary(token:string,scope:SummaryScope,window:SummaryWindow){
 const path=summaryApiPath(scope,window);
 if(await sessionToken()!==token)throw invalid();
 const result=await readWire(await response(path,token));
 if(!exactRecordedSummary(scope,window,result)||await sessionToken()!==token)throw invalid();
 return result;
}
