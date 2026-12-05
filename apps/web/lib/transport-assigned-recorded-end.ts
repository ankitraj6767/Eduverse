import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {transportId} from './transport-staff-contracts';
import {exactTrip,tripCapability,type TripRecord} from './transport-trip-contracts';
import {readServiceDayBody,UnverifiedServiceDay} from './transport-service-day-policy';

const capability=z.strictObject(tripCapability.shape);
const trip=z.strictObject(exactTrip.shape);
const revision=z.string().regex(/^[1-9]\d{0,15}$/).transform(Number).pipe(exactTrip.shape.revision);
export const assignedRecordedEndQuery=z.strictObject({
  trip:transportId,day:exactTrip.shape.serviceOn,direction:exactTrip.shape.direction,revision,
});
type EndSelection=z.output<typeof assignedRecordedEndQuery>;

export function assignedRecordedEndPath(school:string,route:string,selection:EndSelection){
  const path='/workspace/'+transportId.parse(school)+'/transport-routes/'+transportId.parse(route)+'/service-day/recorded-end';
  const query=new URLSearchParams({trip:selection.trip,day:selection.day,direction:selection.direction,revision:String(selection.revision)});
  assignedRecordedEndQuery.parse(Object.fromEntries(query));
  return path+'?'+query;
}
export function assignedRecordedEndHref(school:string,route:string,scope:'ordinary'|'assigned',day:string,record:TripRecord){
  if(scope!=='assigned'||record.state!=='ENDED'||record.serviceOn!==day||!record.revision)return null;
  return assignedRecordedEndPath(school,route,{trip:record.id,day,direction:record.direction,revision:record.revision});
}

async function readPrivateAssignedBody<T>(result:Response,decode:(raw:unknown)=>T) {
  if(!result.headers.get('Cache-Control')?.split(',').some(part=>part.trim().toLowerCase()==='no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedServiceDay();
  }
  return readServiceDayBody(result,decode);
}

export async function readAssignedRecordedEnd(token:string,school:string,route:string,timezone:string,selected:EndSelection){
  const root='/api/v1/schools/'+transportId.parse(school)+'/transport';
  const item=root+'/assigned-routes/'+transportId.parse(route)+'/trips/'+transportId.parse(selected.trip);
  const access=async()=>{
    const proof=await readPrivateAssignedBody(await response(root+'/assigned-trip-capabilities',token),raw=>capability.parse(raw));
    return proof.canRead&&!proof.canPlan&&proof.schoolToday===selected.day&&proof.timezone===timezone;
  };
  if(!await access())return false;
  const current=await readPrivateAssignedBody(await response(item,token),raw=>trip.parse(raw));
  if(current.id!==selected.trip||current.serviceOn!==selected.day||current.direction!==selected.direction||
    current.revision!==selected.revision||current.state!=='ENDED')return false;
  // This is readback of current state, not a receipt for a specific End request.
  // A school day rollover or loss of this lane's capability invalidates it.
  return access();
}
