import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';
const id=z.uuid().refine((value)=>value===value.toLowerCase());
const plain=(limit:number)=>z.string().max(limit).regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+$/u).trim().min(1);
const time=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const opaque=z.string().min(80).max(2800).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const DAY=86_400_000;
export const MY_COVER_PAGE=24;
export const coverProfile=z.object({id:id.nullable(),label:plain(100).nullable(),enabled:z.boolean()})
  .refine(({id,label,enabled})=>(id!==null&&label!==null)||(id===null&&label===null&&!enabled));
export const ownCoveredPeriod=z.object({
  id,coverOn:calendarDay,startsAt:time,endsAt:time,timezone:plain(64),subjectLabel:plain(100),classLabel:plain(100),
}).refine(({startsAt,endsAt})=>startsAt<endsAt);
const span=({from,to}:{from:string;to:string})=>from<=to&&Date.parse(to)-Date.parse(from)<=30*DAY;
export const coverRange=z.strictObject({from:calendarDay,to:calendarDay}).refine(span);
export const coverAddress=z.strictObject({selection:opaque});
export const coverQuery=z.union([coverAddress,coverRange,z.strictObject({})]);
export const coverChoice=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('overlay'),range:coverRange,after:id.optional()}),
  z.object({kind:z.literal('preference'),desired:z.boolean()}),
  z.object({kind:z.literal('confirm'),expectedId:id.nullable(),expectedEnabled:z.boolean(),desired:z.boolean()})
    .refine(({expectedId,expectedEnabled,desired})=>expectedEnabled!==desired&&(expectedId!==null||!expectedEnabled)),
]);
export const confirmCoverPreference=z.strictObject({school:id,selection:opaque,confirmed:z.literal(true)});
export type CoverChoice=z.output<typeof coverChoice>;
export type CoverProfile=z.output<typeof coverProfile>;
export type CoverRange=z.output<typeof coverRange>;
export type OwnCoveredPeriod=z.output<typeof ownCoveredPeriod>;
export function myCoverUrl(school:string,selection?:string){
  const path='/workspace/'+school+'/my-timetable-substitutions';
  return selection?path+'?'+new URLSearchParams({selection}):path;
}
const dayOffset=(day:string,delta:number)=>
  new Date(Math.max(Date.parse('1900-01-01'),Math.min(Date.parse('9999-12-31'),Date.parse(day)+delta*DAY))).toISOString().slice(0,10);
export function coverBounds(today:string){return {min:dayOffset(today,-30),max:dayOffset(today,30)};}
export function coverRangeAllowed(range:CoverRange,today:string){
  const {min,max}=coverBounds(today);
  return span(range)&&range.from>=min&&range.to<=max;
}
export function validOwnCoverPage(rows:OwnCoveredPeriod[],range:CoverRange,after?:string){
  return rows.every(({id,coverOn})=>{
    if((after&&id<=after)||coverOn<range.from||coverOn>range.to)return false;
    after=id;
    return true;
  });
}
export function coverPreferenceMatches(current:CoverProfile,expectedId:string|null,expectedEnabled:boolean){
  return current.id===expectedId&&current.enabled===expectedEnabled;
}
