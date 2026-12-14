import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {transportId} from './transport-staff-contracts';
import {readServiceDayBody,UnverifiedServiceDay} from './transport-service-day-policy';
import {exactTrip,tripCapability,tripRider,tripRoute,TRIP_PAGE,
  type TripDirection,type TripScope,tripPlanCheckQuery,type planTripInput,type transitionTripInput,type markTripInput} from './transport-trip-contracts';

const base=(school:string)=>'/api/v1/schools/'+transportId.parse(school)+'/transport';
const routePath=(scope:TripScope)=>base(scope.school)+'/routes/'+transportId.parse(scope.route)+'/trips';
const item=(scope:TripScope,trip:string)=>routePath(scope)+'/'+transportId.parse(trip);
const page=(after?:string,extra?:Record<string,string>)=>'?'+new URLSearchParams({
  limit:String(TRIP_PAGE+1),...(after?{after:transportId.parse(after)}:{}),...extra,
});
function ordered<T>(rows:T[],key:(item:T)=>string,after?:string){
  if(rows.some((row,i)=>key(row)<=(i?key(rows[i-1]):after??'')))throw new Error('Unexpected trip page order');
  return rows;
}
export async function staffTripCapability(token:string,school:string){
  return tripCapability.parse(await(await response(base(school)+'/trip-capabilities',token)).json());
}
export async function staffOperableTripRoutes(token:string,school:string,after?:string){
  const rows=z.array(tripRoute).max(TRIP_PAGE+1).parse(await(await response(base(school)+'/trip-routes'+page(after),token)).json());
  return ordered(rows,({id})=>id,after);
}
export class ContradictoryStaffTripWindow extends Error {
  constructor(){super('The route trip window has conflicting service date and direction records');}
}
export class IncompleteArchivedTripWindow extends Error {
  constructor(){super('The exact archived trip page could not be verified');}
}

const archivedTripLimit=8192;
const archivedPrivateDirectives=new Set(['private','no-store','no-cache','max-age=0','must-revalidate']);
async function readArchivedTripWindow(reply:Response){
  const cache=reply.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase());
  const media=reply.headers.get('content-type')?.trim();
  const length=reply.headers.get('content-length');
  if(reply.status!==200||reply.headers.has('content-range')||
     !cache?.includes('no-store')||!cache.every(value=>archivedPrivateDirectives.has(value))||
     !media||!/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)||
     (length!==null&&(!/^[0-9]{1,4}$/.test(length)||Number(length)>archivedTripLimit))){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteArchivedTripWindow();
  }
  const reader=reply.body?.getReader();
  if(!reader)throw new IncompleteArchivedTripWindow();
  try{
    const utf8=new TextDecoder('utf-8',{fatal:true});
    let body='',size=0;
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>archivedTripLimit)throw new IncompleteArchivedTripWindow();
      body+=utf8.decode(value,{stream:true});
    }
    if(length!==null&&reply.headers.get('content-encoding')===null&&size!==Number(length))
      throw new IncompleteArchivedTripWindow();
    return z.array(exactTrip.strict()).max(TRIP_PAGE+1).parse(JSON.parse(body+utf8.decode()));
  }catch{
    throw new IncompleteArchivedTripWindow();
  }finally{
    void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}

export async function staffTrips(token:string,scope:TripScope,from:string,to:string,after?:string,
    {requireCompleteArchive=false}:{requireCompleteArchive?:boolean}={}){
  const reply=await response(routePath(scope)+page(after,{from,to}),token);
  const rows=requireCompleteArchive
    ? await readArchivedTripWindow(reply)
    : z.array(exactTrip).max(TRIP_PAGE+1).parse(await reply.json());
  if(requireCompleteArchive&&rows.some((row,index)=>row.id.toLowerCase()!==row.id||
      row.id<=(index?rows[index-1].id:after??'')||row.serviceOn<from||row.serviceOn>to))
    throw new IncompleteArchivedTripWindow();
  if(rows.some(({serviceOn})=>serviceOn<from||serviceOn>to))throw new Error('Trip outside exact date window');
  ordered(rows,({id})=>id,after);
  // The native route has one record per school-local service date and direction,
  // including cancelled records. A conflicting lookahead is not a usable page.
  if(new Set(rows.map(({serviceOn,direction})=>serviceOn+':'+direction)).size!==rows.length)
    throw new ContradictoryStaffTripWindow();
  return rows;
}
export class IncompleteTripPlanRead extends Error {
  constructor(){super('The exact service day is unavailable');}
}
export async function readStaffTripPlan(token:string,scope:TripScope,day:string,direction:TripDirection){
  const input=tripPlanCheckQuery.parse({day,direction});
  // The native unique key allows at most one pickup and one drop-off on
  // this exact route/day, including cancelled history. A third row is not proof.
  const query=new URLSearchParams({from:input.day,to:input.day,limit:'3'});
  const result=await response(routePath(scope)+'?'+query,token);
  if(result.status!==200||result.headers.has('Content-Range')){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteTripPlanRead();
  }
  const body:unknown=await result.json().catch(()=>{throw new IncompleteTripPlanRead();});
  const parsed=z.array(exactTrip).max(2).safeParse(body);
  if(!parsed.success||parsed.data.some(trip=>trip.serviceOn!==input.day)||
    new Set(parsed.data.map(trip=>trip.direction)).size!==parsed.data.length||
    new Set(parsed.data.map(trip=>trip.id.toLowerCase())).size!==parsed.data.length)
    throw new IncompleteTripPlanRead();
  return parsed.data.find(trip=>trip.direction===input.direction)??null;
}
export async function staffExactTrip(token:string,scope:TripScope,id:string,recordedServiceDay=false){
  const result=await response(item(scope,id),token);
  const row=recordedServiceDay?await readServiceDayBody(result,raw=>exactTrip.parse(raw)):exactTrip.parse(await result.json());
  if(row.id!==id){
    if(recordedServiceDay)throw new UnverifiedServiceDay();
    throw new Error('Unexpected trip identity');
  }
  return row;
}
export class IncompleteStaffTripRoster extends Error {
  constructor(){super('Incomplete frozen rider roster');}
}
export async function staffTripRiders(token:string,scope:TripScope,trip:string,after?:string,
    {requireComplete=false}:{requireComplete?:boolean}={}){
  const reply=await response(item(scope,trip)+'/riders'+page(after),token);
  // The read view needs a complete native page, not an accepted, ranged or non-JSON sample.
  if(requireComplete&&(reply.status!==200||reply.headers.has('Content-Range')||
    reply.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json')){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteStaffTripRoster();
  }
  const rows=z.array(tripRider).max(TRIP_PAGE+1).parse(await reply.json());
  return ordered(rows,({studentId})=>studentId,after);
}
export async function planStaffTrip(token:string,scope:TripScope,input:z.output<typeof planTripInput>){
  const result=await response(routePath(scope),token,input,'POST');
  const row=exactTrip.parse(await result.json());
  if(result.status!==201||row.revision!==0||row.state!=='READY'||row.serviceOn!==input.serviceOn||row.direction!==input.direction)
    throw new Error('Trip plan not confirmed');
  return row;
}
export async function transitionStaffTrip(token:string,scope:TripScope,id:string,input:z.output<typeof transitionTripInput>){
  const result=await response(item(scope,id)+'/state',token,input,'PUT');
  const row=exactTrip.parse(await result.json());
  if(result.status!==200||row.id!==id||row.state!==input.state||row.revision!==input.expectedRevision+1)
    throw new Error('Trip state not confirmed');
  return row;
}
export async function markStaffTripRider(token:string,scope:TripScope,id:string,student:string,input:z.output<typeof markTripInput>){
  const result=await response(item(scope,id)+'/riders/'+transportId.parse(student)+'/mark',token,input,'PUT');
  const row=tripRider.parse(await result.json());
  if(result.status!==200||row.studentId!==student||row.mark!==input.mark||row.revision!==input.expectedRevision+1)
    throw new Error('Rider mark not confirmed');
  return row;
}
