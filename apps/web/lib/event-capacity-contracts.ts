import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const EVENT_CAPACITY_READ='event_registration.capacity.read';
export const EVENT_CAPACITY_MANAGE='event_registration.capacity.manage';
export const EVENT_CAPACITY_GRANTS=[EVENT_CAPACITY_READ,EVENT_CAPACITY_MANAGE];
export const eventCapacityId=z.uuid().transform(value=>value.toLowerCase());
export const eventCapacityScope=z.object({school:eventCapacityId,event:eventCapacityId});
export const eventCapacityCapability=z.object({canReadCapacity:z.boolean(),canManageCapacity:z.boolean(),canRegisterSelf:z.boolean(),canReadLinkedChildren:z.boolean(),schoolToday:calendarDay});
export const eventCapacityContext=z.object({
  eventId:eventCapacityId,title:z.string().trim().min(1).max(120),startsOn:calendarDay,
});
const capacity=z.number().int().min(1).max(1000);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const withinWindow=(opensOn:string,closesOn:string)=>opensOn<=closesOn&&Date.parse(closesOn)-Date.parse(opensOn)<90*86400000;
export const eventCapacityView=z.object({
  enabled:z.boolean(),capacity:capacity.nullable(),reserved:z.number().int().min(0).max(1000),
  opensOn:calendarDay.nullable(),closesOn:calendarDay.nullable(),revision,schoolToday:calendarDay,
}).refine(row=>row.capacity===null?
  !row.enabled&&row.reserved===0&&row.opensOn===null&&row.closesOn===null&&row.revision===0:
  row.reserved<=row.capacity&&row.opensOn!==null&&row.closesOn!==null&&withinWindow(row.opensOn,row.closesOn)&&row.revision>0);
export const eventCapacityInput=z.object({
  capacity,opensOn:calendarDay,closesOn:calendarDay,enabled:z.boolean(),expectedRevision:revision.max(Number.MAX_SAFE_INTEGER-1),
}).refine(({opensOn,closesOn})=>withinWindow(opensOn,closesOn));
export const eventCapacityReceipt=z.object({eventId:eventCapacityId,revision});
const numeric=(length:number)=>z.string().max(length).regex(/^(0|[1-9][0-9]*)$/).transform(Number);
export const eventCapacityFieldInput=z.object({
  capacity:numeric(4).pipe(capacity),opensOn:calendarDay,closesOn:calendarDay,
  enabled:z.enum(['enabled','disabled']).transform(value=>value==='enabled'),
  expectedRevision:numeric(16).pipe(revision.max(Number.MAX_SAFE_INTEGER-1)),
}).pipe(eventCapacityInput);
export type CapacityScope=z.output<typeof eventCapacityScope>;
export type CapacityContext=z.output<typeof eventCapacityContext>;
export type CapacityView=z.output<typeof eventCapacityView>;
export type CapacityUpdate=z.output<typeof eventCapacityInput>;
export type CapacityReceipt=z.output<typeof eventCapacityReceipt>;

export function eventCapacityGrants(permissions:string[],flags:z.output<typeof eventCapacityCapability>){
  return {canRead:flags.canReadCapacity&&permissions.includes(EVENT_CAPACITY_READ),canManage:flags.canManageCapacity&&permissions.includes(EVENT_CAPACITY_MANAGE)};
}
export function eventCapacityPath(school:string,event?:string){
  return '/workspace/'+eventCapacityId.parse(school)+'/calendar-event-capacity'+(event?'/'+eventCapacityId.parse(event):'');
}
export function capacityIsUnchanged(config:CapacityView,update:CapacityUpdate){
  return config.capacity===update.capacity&&config.opensOn===update.opensOn&&config.closesOn===update.closesOn&&config.enabled===update.enabled;
}
export function capacityReviewMatches(prior:CapacityView,current:CapacityView){
  return prior.revision===current.revision&&prior.capacity===current.capacity&&prior.opensOn===current.opensOn&&
    prior.closesOn===current.closesOn&&prior.enabled===current.enabled;
}
export function capacityIssue(input:CapacityUpdate,startsOn:string,schoolToday:string,reserved?:number){
  if(input.closesOn>=startsOn)return 'The registration window must close before the event starts.';
  if(schoolToday>=startsOn)return 'The event has started. Its registration capacity is no longer editable.';
  if(input.enabled&&input.closesOn<schoolToday)return 'An enabled window cannot close before today at the school.';
  if(reserved!==undefined&&input.capacity<reserved)return 'Capacity cannot be lower than the occupied seat total.';
}
