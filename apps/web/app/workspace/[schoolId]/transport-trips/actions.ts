'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {transportId} from '../../../../lib/transport-staff-contracts';
import {markStaffTripRider,planStaffTrip,staffExactTrip,staffTripRiders,transitionStaffTrip} from '../../../../lib/transport-trip-api';
import {markTripInput,permittedTripActions,planTripInput,staffTripPath,transitionTripInput,tripPlanCheckPath,tripPlanningDay,tripScopeSchema,
  TRIP_PAGE,validTripMarks,type TripScope} from '../../../../lib/transport-trip-contracts';
import {exactTripRouteAccess} from './access';

export type TripSave={kind:'idle'|'error'|'stale'|'success';message?:string;tripId?:string;day?:string;checkPlanHref?:string};
const stale:TripSave={kind:'stale',message:'This trip or rider changed. Reload and review the exact record before trying again.'};
const denied:TripSave={kind:'error',message:'The selected trip action is not available for this route.'};
const origin=async()=> (await headers()).get('origin')===appOrigin();
function failed(error:unknown,conflict:TripSave=stale):TripSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before recording a trip action.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===409)return conflict;
    if(error.status===400)return {kind:'error',message:'Check the exact school-local date or selected status.'};
  }
  return {kind:'stale',message:'The change was not confirmed. Reload the exact trip before trying again.'};
}
function refresh(scope:TripScope,id?:string){
  revalidatePath(staffTripPath(scope.school,scope.route));
  if(id)revalidatePath(staffTripPath(scope.school,scope.route,id));
}
export async function createReviewedTrip(raw:unknown,form:FormData):Promise<TripSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Review and confirm this route, date, and direction.'};
  const scope=tripScopeSchema.safeParse(raw);
  const input=planTripInput.safeParse({serviceOn:form.get('serviceOn'),direction:form.get('direction')});
  if(!scope.success||!input.success)return {kind:'error',message:'Choose a school-local date and a direction.'};
  const access=await exactTripRouteAccess(scope.data,true);
  if(access.route.state!=='PUBLISHED')return stale;
  if(!tripPlanningDay(input.data.serviceOn,access.schoolToday))return {kind:'error',message:'Plan from today through the next 90 days in the school’s time zone.'};
  try {
    const row=await planStaffTrip(access.token,scope.data,input.data);
    refresh(scope.data);
    return {kind:'success',message:'Trip planned. No riders were recorded and no message was sent.',tripId:row.id,day:row.serviceOn};
  }catch(error){
    if(error instanceof ApiError&&[400,401,403,404].includes(error.status))return failed(error);
    return {kind:'stale',message:'This request was not confirmed. Check the exact route, date and direction before trying again.',
      checkPlanHref:tripPlanCheckPath(scope.data,input.data.serviceOn,input.data.direction)};
  }
}
export async function saveReviewedTripState(raw:unknown,rawTrip:string,form:FormData):Promise<TripSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Confirm the exact trip action before continuing.'};
  const scope=tripScopeSchema.safeParse(raw), id=transportId.safeParse(rawTrip);
  const input=transitionTripInput.safeParse({state:form.get('state'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return denied;
  const access=await exactTripRouteAccess(scope.data,input.data.state==='CANCELLED');
  try {
    const trip=await staffExactTrip(access.token,scope.data,id.data);
    if(trip.revision!==input.data.expectedRevision||
      !permittedTripActions(trip,access.route,access.canPlan,access.schoolToday).includes(input.data.state))return stale;
    await transitionStaffTrip(access.token,scope.data,id.data,input.data);
    refresh(scope.data,id.data);
    return {kind:'success',message:input.data.state==='STARTED'?'Trip started. The eligible rider roster is now frozen.':
      input.data.state==='ENDED'?'Trip ended. Rider marks are now closed.':'Trip cancelled. No other route or trip was changed.'};
  }catch(error){return failed(error);}
}
export async function saveReviewedRider(raw:unknown,rawTrip:string,rawStudent:string,rawAfter:string|undefined,form:FormData):Promise<TripSave>{
  if(!await origin()||form.get('confirmed')!=='yes')return {kind:'error',message:'Review and confirm the exact rider’s mark.'};
  const scope=tripScopeSchema.safeParse(raw), tripId=transportId.safeParse(rawTrip), student=transportId.safeParse(rawStudent);
  const after=transportId.optional().safeParse(rawAfter);
  const input=markTripInput.safeParse({mark:form.get('mark'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!tripId.success||!student.success||!after.success||!input.success)return denied;
  const access=await exactTripRouteAccess(scope.data);
  try {
    const trip=await staffExactTrip(access.token,scope.data,tripId.data);
    if(!validTripMarks(trip).includes(input.data.mark))return stale;
    const rows=await staffTripRiders(access.token,scope.data,tripId.data,after.data);
    const rider=rows.slice(0,TRIP_PAGE).find(({studentId})=>studentId===student.data);
    if(!rider||rider.revision!==input.data.expectedRevision)return stale;
    if(rider.mark===input.data.mark)return {kind:'error',message:'The rider already has that mark.'};
    await markStaffTripRider(access.token,scope.data,tripId.data,student.data,input.data);
    refresh(scope.data,tripId.data);
    return {kind:'success',message:'The reviewed rider mark was saved for this exact trip.'};
  }catch(error){return failed(error);}
}
