import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const id=z.uuid().refine((value)=>value===value.toLowerCase());
const plain=(limit:number)=>z.string().max(limit).regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+$/u).trim().min(1);
const wall=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const zone=plain(64); // Stored label only; never reinterpret the serving clock time.
const opaque=z.string().min(80).max(2800).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const DAY=86_400_000;
const dates={from:calendarDay,to:calendarDay};
const span=({from,to}:{from:string;to:string})=>from<=to&&Date.parse(to)-Date.parse(from)<=30*DAY;
export const MEMBER_CANTEEN_PAGE=24;
export const memberCanteenCaps=z.object({enabled:z.boolean(),disclaimer:plain(240),schoolToday:calendarDay.nullable()})
  .refine(({enabled,schoolToday})=>enabled===(schoolToday!==null));
export const memberCanteenMenu=z.object({
  id,categoryLabel:plain(100),servingOn:calendarDay,startsAt:wall,endsAt:wall,timezone:zone,
  foods:z.array(plain(80)).min(1).max(12),disclaimer:plain(240),
}).refine(({startsAt,endsAt})=>startsAt<endsAt);
export const canteenRange=z.strictObject(dates).refine(span);
export const canteenSelectionQuery=z.strictObject({selection:opaque});
export const canteenTodayQuery=z.strictObject({today:z.literal('1')});
export const canteenQuery=z.union([canteenRange,canteenSelectionQuery,canteenTodayQuery,z.strictObject({})]);
export const canteenChoice=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('list'),range:canteenRange,after:id.optional()}),
  z.object({kind:z.literal('detail'),range:canteenRange,menu:id,servingOn:calendarDay,listAfter:id.optional()})
    .refine(({range,servingOn})=>servingOn>=range.from&&servingOn<=range.to),
]);
export type CanteenRange=z.output<typeof canteenRange>;
export type CanteenChoice=z.output<typeof canteenChoice>;
export type PublishedCanteenMenu=z.output<typeof memberCanteenMenu>;
export function memberCanteenUrl(school:string,selection?:string){
  const base='/workspace/'+school+'/my-canteen';
  return selection?base+'?'+new URLSearchParams({selection}):base;
}
export function shiftCanteenDay(day:string,delta:number){
  return new Date(Math.max(Date.parse('1900-01-01'),Math.min(Date.parse('9999-12-31'),Date.parse(day)+delta*DAY))).toISOString().slice(0,10);
}
export function canteenBounds(today:string){
  return {min:shiftCanteenDay(today,-30),max:shiftCanteenDay(today,90)};
}
export function canteenRangeAllowed(range:CanteenRange,today:string){
  const {min,max}=canteenBounds(today);
  return span(range)&&range.from>=min&&range.to<=max;
}
export function orderedCanteenPage(rows:PublishedCanteenMenu[],range:CanteenRange,after?:string){
  return rows.every(({id,servingOn})=>{
    if((after&&id<=after)||servingOn<range.from||servingOn>range.to)return false;
    after=id;
    return true;
  });
}
