import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {sessionToken} from './auth';
import {parseExactPageJson} from './custom-page-private-wire';
import {OWN_CONFERENCE_GRANT,ownConferenceMembership,ownConferenceAssignment,ownConferenceCapability,ownConferenceScope,
  ownConferenceQuery,ownConferenceApiPath,parseOwnConferencePage,type OwnConferenceMembership,type OwnConferenceScope,type OwnConferenceAssignment} from './own-assigned-conference-contracts';

const invalid=()=>Error('Own conference schedule could not be verified');
const cacheDirectives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
async function readWire(reply:Response,max:number){
  const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(value=>value.trim().toLowerCase()),
    mime=h.get('content-type')??'',length=h.get('content-length'),age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(reply.status!==200||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(value=>cacheDirectives.has(value))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
    (coding!==undefined&&!encodings.has(coding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>max))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
    void reply.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=reply.body?.getReader();if(!reader)throw invalid();
  let timer:ReturnType<typeof setTimeout>|undefined,done=false;
  const read=async()=>{
    let bytes=0,text='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const part=await reader.read();if(part.done){done=true;break;}
      bytes+=part.value.byteLength;if(bytes>max)throw invalid();text+=decoder.decode(part.value,{stream:true});}
    if((!coding||coding==='identity')&&length!==null&&Number(length)!==bytes)throw invalid();
    return parseExactPageJson(text+decoder.decode(),max);
  };
  try{return await Promise.race([read(),new Promise<never>((_,reject)=>{timer=setTimeout(()=>reject(invalid()),8_000);})]);}
  finally{if(timer!==undefined)clearTimeout(timer);if(!done)void reader.cancel().catch(()=>{});reader.releaseLock();}
}
function assignmentSame(a:OwnConferenceAssignment,b:OwnConferenceAssignment){
  return a.yearId===b.yearId&&a.classId===b.classId&&a.yearLabel===b.yearLabel&&a.label===b.label&&
    a.section===b.section&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn;
}
async function current(token:string){if(!token||await sessionToken()!==token)throw invalid();}
async function fetchPrivate(token:string,path:string,max:number){
  await current(token);const value=await readWire(await response(path,token),max);await current(token);return value;
}
async function memberRows(token:string){
  const schools=z.array(ownConferenceMembership).max(400).parse(await fetchPrivate(token,'/api/v1/me/schools',1024*1024));
  if(new Set(schools.map(row=>row.id)).size!==schools.length)throw invalid();
  return schools;
}
export async function openOwnConferenceSchool(token:string,schoolId:string){
  const id=ownConferenceMembership.shape.id.parse(schoolId);
  const exact=(await memberRows(token)).find(row=>row.id===id);
  if(!exact||!exact.permissions.includes(OWN_CONFERENCE_GRANT))throw invalid();
  return exact;
}
async function proveMembership(token:string,initial:OwnConferenceMembership){
  const exact=await openOwnConferenceSchool(token,initial.id);
  if(exact.slug!==initial.slug||exact.displayName!==initial.displayName)throw invalid();
  return exact;
}
async function proof(token:string,initial:OwnConferenceMembership,scope:OwnConferenceScope){
  await proveMembership(token,initial);
  const root='/api/v1/schools/'+scope.schoolId;
  const rows=z.array(ownConferenceAssignment).max(400).parse(await fetchPrivate(token,root+'/my-classes',1024*1024));
  const identities=new Set<string>(),years=new Map<string,string>();
  for(const row of rows){
    const key=row.yearId+'/'+row.classId,year=JSON.stringify([row.yearLabel,row.startsOn,row.endsOn]);
    if(identities.has(key)||(years.has(row.yearId)&&years.get(row.yearId)!==year))throw invalid();
    identities.add(key);years.set(row.yearId,year);
  }
  const group=rows.find(row=>row.yearId===scope.yearId&&row.classId===scope.classId);
  if(!group)throw invalid();
  // Capability confirms the independent module; canPlanForOthers never broadens this own-only route.
  ownConferenceCapability.parse(await fetchPrivate(token,root+'/conference-capabilities',512));
  const school=await proveMembership(token,initial);
  return {group,school};
}
export async function readOwnConferenceSchedule(token:string,original:OwnConferenceMembership,raw:OwnConferenceScope,after?:string){
  const scope=ownConferenceScope.parse(raw),initial=ownConferenceMembership.parse(original);
  ownConferenceQuery.parse({year:scope.yearId,class:scope.classId,...(after!==undefined?{after}:{})});
  if(scope.schoolId!==initial.id||!initial.permissions.includes(OWN_CONFERENCE_GRANT))throw invalid();
  const before=await proof(token,initial,scope);
  const page=parseOwnConferencePage(await fetchPrivate(token,ownConferenceApiPath(scope,after),16384),after);
  const later=await proof(token,initial,scope);
  await current(token);
  if(!assignmentSame(before.group,later.group))throw invalid();
  return {...page,school:later.school,group:later.group};
}
