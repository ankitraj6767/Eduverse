'use server';
import {headers} from 'next/headers';
import {z} from 'zod';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {getCalendarEventCapacityContext,readCalendarEventCapacity,writeCalendarEventCapacity} from '../../../../lib/event-capacity-api';
import {capacityIsUnchanged,capacityIssue,capacityReviewMatches,eventCapacityContext,eventCapacityFieldInput,
  eventCapacityScope,eventCapacityView,type CapacityReceipt} from '../../../../lib/event-capacity-contracts';
import {eventCapacityAccess} from './access';

export type CapacitySave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:CapacityReceipt};
const denied:CapacitySave={kind:'invalid',message:'This exact event is not available for registration capacity changes.'};
const stale:CapacitySave={kind:'stale',message:'This setup could not be saved. Its revision, occupied seats, or registration window may have changed. Verify the exact event before trying again.'};
const reviewSchema=z.object({event:eventCapacityContext,capacity:eventCapacityView.nullable()});
export async function saveReviewedCapacity(rawScope:unknown,rawReview:unknown,form:FormData):Promise<CapacitySave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'invalid',message:'Review and confirm the exact event, seat capacity, window and revision.'};
  const scope=eventCapacityScope.safeParse(rawScope),review=reviewSchema.safeParse(rawReview);
  if(!scope.success||!review.success||scope.data.event!==review.data.event.eventId)return denied;
  const input=eventCapacityFieldInput.safeParse({
    capacity:form.get('capacity'),opensOn:form.get('opensOn'),closesOn:form.get('closesOn'),enabled:form.get('enabled'),
    expectedRevision:review.data.capacity?String(review.data.capacity.revision):form.get('expectedRevision'),
  });
  if(!input.success)return {kind:'invalid',message:'Enter a capacity from 1 to 1,000, a window of no more than 90 inclusive days and a valid revision.'};
  const access=await eventCapacityAccess(scope.data.school,true);
  if(access.grants.canRead!==!!review.data.capacity)return denied;
  try{
    const exact=await getCalendarEventCapacityContext(access.token,scope.data);
    if(exact.title!==review.data.event.title||exact.startsOn!==review.data.event.startsOn)return stale;
    const fresh=access.grants.canRead?await readCalendarEventCapacity(access.token,scope.data):null;
    if(fresh&&review.data.capacity&&!capacityReviewMatches(review.data.capacity,fresh))return stale;
    const issue=capacityIssue(input.data,exact.startsOn,fresh?.schoolToday??access.schoolToday,fresh?.reserved);
    if(issue)return {kind:'invalid',message:issue};
    if(fresh&&capacityIsUnchanged(fresh,input.data))return {kind:'invalid',message:'Change a capacity or window value before saving.'};
  }catch(cause){
    if(cause instanceof ApiError&&(cause.status===403||cause.status===404))return denied;
    return {kind:'invalid',message:'The exact published event could not be rechecked. Nothing was submitted.'};
  }
  try{
    const receipt=await writeCalendarEventCapacity(access.token,scope.data,input.data);
    return {kind:'saved',receipt,message:'Registration settings confirmed. No existing seat or calendar record was changed and no notice was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===403||cause.status===404)return denied;
      if(cause.status===409)return stale;
      if(cause.status===400)return {kind:'invalid',message:'Check the reviewed inclusive date window and capacity against the event dates.'};
    }
    return {kind:'uncertain',message:'The change was not confirmed. Verify the exact event before trying again; no automatic retry was made.'};
  }
}
