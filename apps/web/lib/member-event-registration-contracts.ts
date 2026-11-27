import { z } from 'zod';
import { calendarDay, calendarWindowSchema } from './calendar-event-contracts.ts';
import type { PublishedCalendarEvent } from './my-calendar-contracts.ts';

const id=z.uuid().refine((value)=>value===value.toLowerCase());
const opaque=z.string().min(80).max(3000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const proof={event:id,range:calendarWindowSchema};
export const memberEventCaps=z.object({
  canReadCapacity:z.boolean(),canManageCapacity:z.boolean(),canRegisterSelf:z.boolean(),canReadLinkedChildren:z.boolean(),schoolToday:calendarDay,
});
export const eventSeatReceipt=z.object({id,state:z.enum(['REGISTERED','CANCELLED']),revision:z.union([z.literal(0),z.literal(1)])})
  .refine(({state,revision})=>revision===(state==='REGISTERED'?0:1));
export const memberEventStatus=z.object({
  enabled:z.boolean(),accepting:z.boolean(),seatAvailable:z.boolean(),canRegister:z.boolean(),canCancel:z.boolean(),
  opensOn:calendarDay.nullable(),closesOn:calendarDay.nullable(),schoolToday:calendarDay,registration:eventSeatReceipt.nullable(),
}).refine(({enabled,accepting,seatAvailable,canRegister,canCancel,opensOn,closesOn,registration})=>
  (opensOn===null)===(closesOn===null) && (!opensOn||!closesOn||opensOn<=closesOn) &&
  (!enabled||opensOn!==null) && (!accepting||enabled) && (!seatAvailable||accepting) &&
  (!canRegister||(seatAvailable&&registration?.state!=='REGISTERED')) &&
  (!canCancel||registration?.state==='REGISTERED'));
export const memberEventQuery=z.strictObject({selection:opaque});
export const memberEventChoice=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('event'),...proof}),
  z.object({kind:z.literal('self'),...proof}),
  z.object({kind:z.literal('children'),...proof,after:id.optional()}),
  z.object({kind:z.literal('child'),...proof,child:id,childAfter:id.optional()}),
  z.object({kind:z.literal('register'),...proof}),
  z.object({kind:z.literal('cancel'),...proof}),
  z.object({kind:z.literal('submit-register'),...proof,operation:id}),
  z.object({kind:z.literal('submit-cancel'),...proof,registration:id,revision:z.literal(0)}),
]);
export const memberEventConfirm=z.strictObject({school:id,selection:opaque,confirmed:z.literal(true)});
export type MemberEventChoice=z.output<typeof memberEventChoice>;
export type MemberEventStatus=z.output<typeof memberEventStatus>;
export type MemberEventReview=Extract<MemberEventChoice,{kind:'submit-register'|'submit-cancel'}>;

export const mayOfferEventRegistration=(row:Pick<PublishedCalendarEvent,'kind'>,flags:{canRegisterSelf:boolean;canReadLinkedChildren:boolean})=>
  row.kind==='EVENT'&&(flags.canRegisterSelf||flags.canReadLinkedChildren);
export function memberEventUrl(school:string,selection:string) {
  return '/workspace/'+school+'/my-calendar/registration?'+new URLSearchParams({selection});
}
