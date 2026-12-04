import 'server-only';
import {response} from './api';
import {readEventPublication} from './event-publication-check';
import {eventCapacityCapability,eventCapacityContext,eventCapacityId,eventCapacityInput,eventCapacityReceipt,eventCapacityScope,
  eventCapacityView,type CapacityScope,type CapacityUpdate} from './event-capacity-contracts';

const base=(school:string)=>'/api/v1/schools/'+eventCapacityId.parse(school);
function capacityPath(raw:CapacityScope){
  const {school,event}=eventCapacityScope.parse(raw);
  return base(school)+'/calendar-events/'+event+'/registration-capacity';
}
export async function getEventCapacityCapability(token:string,school:string,requireWhole=false){
  const reply=await response(base(school)+'/calendar-event-registration/capabilities',token);
  return requireWhole?readEventPublication(reply,raw=>eventCapacityCapability.parse(raw)):
    eventCapacityCapability.parse(await reply.json());
}
export async function getCalendarEventCapacityContext(token:string,scope:CapacityScope){
  const row=eventCapacityContext.parse(await(await response(capacityPath(scope)+'/context',token)).json());
  if(row.eventId!==scope.event)throw Error('Unexpected event capacity context');
  return row;
}
export async function readCalendarEventCapacity(token:string,scope:CapacityScope){
  return eventCapacityView.parse(await(await response(capacityPath(scope),token)).json());
}
export async function writeCalendarEventCapacity(token:string,scope:CapacityScope,raw:CapacityUpdate){
  const input=eventCapacityInput.parse(raw);
  const res=await response(capacityPath(scope),token,input,'PUT');
  const receipt=eventCapacityReceipt.parse(await res.json());
  if(res.status!==200||receipt.eventId!==scope.event||
     !(receipt.revision===input.expectedRevision+1||(input.expectedRevision>0&&receipt.revision===input.expectedRevision)))
    throw Error('Event capacity was not confirmed');
  return receipt;
}
