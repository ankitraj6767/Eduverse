import {z} from 'zod';
import {transportId} from './transport-staff-contracts.ts';

export const TRANSPORT_TRIP_MANAGE='transport.trips.manage';
export const TRANSPORT_TRIP_ASSIGNED='transport.trips.assigned';
export const TRANSPORT_TRIP_GRANTS=[TRANSPORT_TRIP_MANAGE,TRANSPORT_TRIP_ASSIGNED] as const;
export const TRIP_PAGE=20;
const localDate=z.iso.date().refine((v)=>!v.startsWith('0000-'));
const rev=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const revisionForm=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(rev.max(Number.MAX_SAFE_INTEGER-1));
const label=(max:number)=>z.string().trim().min(1).max(max).regex(/^[^\p{Cc}]+$/u);
const direction=z.enum(['PICKUP','DROP_OFF']);
const state=z.enum(['READY','STARTED','ENDED','CANCELLED']);
const change=z.enum(['STARTED','ENDED','CANCELLED']);
const mark=z.enum(['BOARDED','ABSENT','DROPPED_OFF']);
export const tripCapability=z.object({
  canRead:z.boolean(),canPlan:z.boolean(),schoolToday:localDate,
  timezone:z.string().min(1).max(80).regex(/^[A-Za-z0-9_+.\/:-]+$/),
}).refine((value)=>!value.canPlan||value.canRead);
export const tripRoute=z.object({id:transportId,code:z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,29}$/),label:label(120),state:z.enum(['PUBLISHED','ARCHIVED'])});
export const exactTrip=z.object({id:transportId,serviceOn:localDate,direction,state,revision:rev});
export const tripRider=z.object({studentId:transportId,studentName:label(160),stopLabel:label(120),mark:z.enum(['UNMARKED',...mark.options]),revision:rev});
const dayMillis=86_400_000;
export function tripDayGap(from:string,to:string){return (Date.parse(to)-Date.parse(from))/dayMillis;}
export function validTripWindow(from:string,to:string){
  const gap=tripDayGap(from,to);
  return localDate.safeParse(from).success&&localDate.safeParse(to).success&&gap>=0&&gap<=31;
}
export function tripPlanningDay(day:string,today:string){
  const gap=tripDayGap(today,day);
  return localDate.safeParse(today).success&&localDate.safeParse(day).success&&gap>=0&&gap<=90;
}
export function tripCalendarShift(day:string,by:number){
  return new Date(Date.parse(day)+dayMillis*by).toISOString().slice(0,10);
}
export const tripRouteListQuery=z.strictObject({routeAfter:transportId.optional()});
const windowFields={from:localDate.optional(),to:localDate.optional()};
const windowOk=({from,to}:{from?:string;to?:string})=>!from&&!to||!!from&&!!to&&validTripWindow(from,to);
export const tripListQuery=z.strictObject({routeAfter:transportId.optional(),...windowFields,after:transportId.optional()})
  .refine((value)=>windowOk(value)&&(!value.after||!!value.from));
export const tripDetailQuery=z.strictObject({routeAfter:transportId.optional(),...windowFields,
  tripAfter:transportId.optional(),riderAfter:transportId.optional(),recordedDirection:direction.optional()})
  .refine((value)=>windowOk(value)&&(!value.tripAfter||!!value.from)&&
    (!value.recordedDirection||!!value.from&&value.from===value.to&&!value.tripAfter));
export const planTripInput=z.strictObject({serviceOn:localDate,direction});
export const tripPlanCheckQuery=z.strictObject({day:localDate,direction,routeAfter:transportId.optional()});
export type TripDirection=z.output<typeof direction>;
export function tripPlanCheckPath(scope:TripScope,day:string,selected:TripDirection){
  const params=new URLSearchParams({day,direction:selected,...(scope.routeAfter?{routeAfter:scope.routeAfter}:{})});
  return staffTripPath(scope.school,scope.route)+'/plan-check?'+params;
}
export const transitionTripInput=z.strictObject({state:change,expectedRevision:revisionForm});
export const markTripInput=z.strictObject({mark,expectedRevision:revisionForm});
export const tripScopeSchema=z.strictObject({school:transportId,route:transportId,routeAfter:transportId.optional()});
export type TripScope=z.output<typeof tripScopeSchema>;
export type TripRecord=z.output<typeof exactTrip>;
export type TripRoute=z.output<typeof tripRoute>;
export type TripRider=z.output<typeof tripRider>;
export type TripTransition=z.output<typeof change>;
export type TripMark=z.output<typeof mark>;
export function permittedTripActions(trip:TripRecord,route:TripRoute,canPlan:boolean,today:string):TripTransition[]{
  const actions:TripTransition[]=[];
  if(trip.state==='READY'&&trip.serviceOn===today&&route.state==='PUBLISHED')actions.push('STARTED');
  if(trip.state==='STARTED')actions.push('ENDED');
  if(canPlan&&(trip.state==='READY'||trip.state==='STARTED'))actions.push('CANCELLED');
  return actions;
}
export function validTripMarks(trip:TripRecord):TripMark[]{
  return trip.state==='STARTED'?[trip.direction==='PICKUP'?'BOARDED':'DROPPED_OFF','ABSENT']:[];
}
export function staffTripPath(school:string,route?:string,trip?:string,filters?:{
  routeAfter?:string;from?:string;to?:string;after?:string;tripAfter?:string;riderAfter?:string;
  recordedDirection?:TripDirection;
}){
  const base='/workspace/'+school+'/transport-trips'+(route?'/'+route:'')+(trip?'/'+trip:'');
  const params=new URLSearchParams();
  for(const [key,v] of Object.entries(filters??{}))if(v)params.set(key,v);
  return base+(params.size?'?'+params:'');
}
// The current operable-route GET uses PostgreSQL UUID byte order and id > routeAfter.
// A valid immediate predecessor makes this exact route first if still authorized,
// even beyond the first page of the user's ordinary route directory.
export function recordedServiceDayTripPath(school:string,route:string,serviceScope:'ordinary'|'assigned',day:string,trip:TripRecord){
  // Trip routes and exact reads choose current native authority; they cannot force
  // the narrower assigned-only route view through a concurrent grant change.
  if(serviceScope!=='ordinary')return null;
  const scope=tripScopeSchema.safeParse({school,route});
  const exact=exactTrip.safeParse(trip);
  if(!scope.success||!exact.success||exact.data.serviceOn!==day)return null;
  const key=BigInt('0x'+scope.data.route.replaceAll('-',''));
  let routeAfter:string|undefined;
  if(key!==0n){
    const hex=(key-1n).toString(16).padStart(32,'0');
    const cursor=transportId.safeParse(hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/,'$1-$2-$3-$4-$5'));
    if(!cursor.success)return null; // No broader cursor or guessed directory page.
    routeAfter=cursor.data;
  }
  return staffTripPath(scope.data.school,scope.data.route,exact.data.id,{routeAfter,from:day,to:day,recordedDirection:exact.data.direction});
}
export function matchesRecordedServiceDayTrip(trip:TripRecord,selection:z.output<typeof tripDetailQuery>){
  return selection.recordedDirection===undefined||
    trip.serviceOn===selection.from&&trip.serviceOn===selection.to&&trip.direction===selection.recordedDirection;
}

export const tripDirectionLabel={PICKUP:'Pickup',DROP_OFF:'Drop-off'};
export const tripStateLabel={READY:'Ready',STARTED:'Started',ENDED:'Ended',CANCELLED:'Cancelled'};
export const tripMarkLabel={UNMARKED:'Unmarked',BOARDED:'Boarded',ABSENT:'Absent',DROPPED_OFF:'Dropped off'};
