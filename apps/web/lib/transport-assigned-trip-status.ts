import 'server-only';
import {z} from 'zod';
import {memberships,response} from './api';
import {sessionToken} from './auth';
import {TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE,transportId} from './transport-staff-contracts';
import {exactTrip,TRANSPORT_TRIP_ASSIGNED,TRANSPORT_TRIP_MANAGE,tripCapability,type TripRecord} from './transport-trip-contracts';

const revision=z.string().regex(/^(?:0|[1-9][0-9]{0,15})(?![\s\S])/).transform(Number).pipe(exactTrip.shape.revision);
export const assignedTripStatusQuery=z.strictObject({
  trip:transportId,day:exactTrip.shape.serviceOn,direction:exactTrip.shape.direction,
  revision,state:exactTrip.shape.state,
});
type Selection=z.output<typeof assignedTripStatusQuery>;
export function hasAssignedTripStatusGrant(permissions:readonly string[]){
  return permissions.includes(TRANSPORT_ROUTE_ASSIGNED)&&permissions.includes(TRANSPORT_TRIP_ASSIGNED)&&
    !permissions.includes(TRANSPORT_TRIP_MANAGE)&&!permissions.includes(TRANSPORT_ROUTE_MANAGE);
}
export function assignedTripStatusPath(school:string,route:string,selection:Selection){
  const base='/workspace/'+transportId.parse(school)+'/transport-routes/'+transportId.parse(route)+'/service-day/trip-status';
  const query=new URLSearchParams({trip:selection.trip,day:selection.day,direction:selection.direction,
    revision:String(selection.revision),state:selection.state});
  assignedTripStatusQuery.parse(Object.fromEntries(query));
  return base+'?'+query;
}
export function assignedTripStatusHref(school:string,route:string,scope:'ordinary'|'assigned',
    permissions:readonly string[],day:string,record:TripRecord){
  if(scope!=='assigned'||!hasAssignedTripStatusGrant(permissions)||record.serviceOn!==day)return null;
  return assignedTripStatusPath(school,route,{trip:record.id,day,direction:record.direction,revision:record.revision,state:record.state});
}
class UnverifiedStatus extends Error {}
const ws='[ \\t\\r\\n]*';
const stringValue=(pattern:string)=>'"'+pattern+'"';
const capabilityFields={
  canRead:'(?:true|false)',canPlan:'(?:true|false)',
  schoolToday:stringValue('[0-9]{4}-[0-9]{2}-[0-9]{2}'),
  timezone:stringValue('[A-Za-z0-9_+./:-]{1,80}'),
};
const tripFields={
  id:stringValue('[0-9a-f-]{36}'),serviceOn:stringValue('[0-9]{4}-[0-9]{2}-[0-9]{2}'),
  direction:stringValue('(?:PICKUP|DROP_OFF)'),state:stringValue('(?:READY|STARTED|ENDED|CANCELLED)'),
  revision:'(?:0|[1-9][0-9]{0,15})',
};
// Native DTOs are flat strings, booleans and canonical integers. This narrow
// grammar rejects duplicate, escaped or additional keys before JSON.parse.
function strictFlat(raw:string,fields:Record<string,string>){
  const outer=new RegExp('^'+ws+'\\{'+ws+'([^{}]*)'+ws+'\\}'+ws+'(?![\\s\\S])').exec(raw);
  if(!outer)throw new UnverifiedStatus();
  const parts=outer[1].split(',');
  if(parts.length!==Object.keys(fields).length)throw new UnverifiedStatus();
  const seen=new Set<string>();
  for(const field of parts){
    const entry=new RegExp('^'+ws+'"([A-Za-z]+)"'+ws+':'+ws+'(.*?)(?:'+ws+')(?![\\s\\S])').exec(field);
    if(!entry||!Object.hasOwn(fields,entry[1])||seen.has(entry[1])||
      !new RegExp('^(?:'+fields[entry[1]]+')(?![\\s\\S])').test(entry[2]))throw new UnverifiedStatus();
    seen.add(entry[1]);
  }
  return JSON.parse(raw) as unknown;
}
async function privateExact(reply:Response,fields:Record<string,string>){
  const media=reply.headers.get('Content-Type')??'';
  if(reply.status!==200||reply.redirected||!reply.body||reply.headers.has('Content-Range')||
    reply.headers.get('Cache-Control')?.trim().toLowerCase()!=='no-store'||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:"utf-8"|utf-8))?$/i.test(media.trim())){
    void reply.body?.cancel().catch(()=>{});throw new UnverifiedStatus();
  }
  const reader=reply.body.getReader(),bytes=new Uint8Array(4096);
  let offset=0;
  try{
    for(;;){
      const next=await reader.read();if(next.done)break;
      if(next.value.byteLength>bytes.length-offset)throw new UnverifiedStatus();
      bytes.set(next.value,offset);offset+=next.value.byteLength;
    }
    return strictFlat(new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset)),fields);
  }finally{
    bytes.fill(0);void reader.cancel().catch(()=>{});reader.releaseLock();
  }
}
const capability=z.strictObject(tripCapability.shape),trip=z.strictObject(exactTrip.shape);
export async function readAssignedTripStatus(token:string,school:string,route:string,selection:Selection){
  const schoolKey=transportId.parse(school),routeKey=transportId.parse(route);
  const root='/api/v1/schools/'+schoolKey+'/transport';
  const item=root+'/assigned-routes/'+routeKey+'/trips/'+transportId.parse(selection.trip);
  const current=async()=>{
    if(await sessionToken()!==token)return null;
    const candidates=(await memberships(token,{requireCompleteResponse:true})).filter(item=>item.id===schoolKey);
    if(candidates.length!==1||!hasAssignedTripStatusGrant(candidates[0].permissions))return null;
    const cap=capability.parse(await privateExact(await response(root+'/assigned-trip-capabilities',token),capabilityFields));
    if(!cap.canRead||cap.canPlan||cap.schoolToday!==selection.day||await sessionToken()!==token)return null;
    return {timezone:cap.timezone,schoolName:candidates[0].displayName};
  };
  try{
    const before=await current();if(!before)return null;
    const matches=(record:TripRecord)=>record.id===selection.trip&&record.serviceOn===selection.day&&
      record.direction===selection.direction&&record.state===selection.state&&record.revision===selection.revision;
    const record=trip.parse(await privateExact(await response(item,token),tripFields));
    if(!matches(record))return null;
    const after=await current();
    if(!after||after.timezone!==before.timezone||after.schoolName!==before.schoolName)return null;
    // Generic assigned capability can remain true through a peer route. Finish
    // with a fresh narrow selected-route point, never infer its grant from that
    // aggregate proof. The native point also rechecks today's school day.
    const confirmed=trip.parse(await privateExact(await response(item,token),tripFields));
    if(!matches(confirmed)||await sessionToken()!==token)return null;
    return {record:confirmed,timezone:after.timezone,schoolName:after.schoolName};
  }catch{return null;}
}
