import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const CONFERENCE_MANAGE='conferences.slots.manage',CONFERENCE_ASSIGNED='conferences.slots.assigned',CONFERENCE_PAGE=20;
export const CONFERENCE_GRANTS=[CONFERENCE_MANAGE,CONFERENCE_ASSIGNED] as const;
const label=z.string().trim().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
const timestamp=z.iso.datetime({offset:true});
const day=z.iso.date().refine(value=>value>='1900-01-01');
const clock=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const offset=z.string().trim().regex(/^[+-](?:(?:0[0-9]|1[0-7]):[0-5][0-9]|18:00)$/).refine(value=>value!=='-00:00');
const timezone=z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/).refine(value=>{
  try{new Intl.DateTimeFormat('en',{timeZone:value});return true;}catch{return false;}
});
export const staffConferenceCapability=z.strictObject({canPlanForOthers:z.boolean(),timezone});
export const staffConferenceSlot=z.strictObject({
  id:schoolIdSchema,label,facilitatorLabel:label,timezone,startsAt:timestamp,endsAt:timestamp,
  state:z.enum(['OPEN','CANCELLED']),revision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),reserved:z.boolean(),
}).refine(({startsAt,endsAt,state,reserved})=>Date.parse(endsAt)>Date.parse(startsAt)&&(state!=='CANCELLED'||!reserved));
export const staffConferenceScope=z.strictObject({school:schoolIdSchema,year:schoolIdSchema,cls:schoolIdSchema});
export const conferenceFilters=z.strictObject({year:schoolIdSchema.optional(),class:schoolIdSchema.optional(),after:schoolIdSchema.optional()})
  .refine(item=>(!item.class||!!item.year)&&(!item.after||!!item.class));
export const conferenceSlotCheckQuery=z.strictObject({year:schoolIdSchema,class:schoolIdSchema,after:schoolIdSchema.optional()});
export const conferencePlanForm=z.strictObject({label,facilitatorLabel:label,day,start:clock,end:clock,startOffset:offset,
  endOffset:z.union([z.literal(''),offset])});
export type ConferencePlanForm=z.output<typeof conferencePlanForm>;
export type ConferencePlan={label:string;facilitatorLabel:string;startsAt:string;endsAt:string};
export type StaffConferenceScope=z.output<typeof staffConferenceScope>;
export type StaffConferenceSlot=z.output<typeof staffConferenceSlot>;
export function conferencePath(school:string,filter?:z.input<typeof conferenceFilters>){
  const root='/workspace/'+schoolIdSchema.parse(school)+'/conference-slots';
  const {year,class:cls,after}=conferenceFilters.parse(filter??{});
  const query=new URLSearchParams({...(year?{year}:{}),...(cls?{class:cls}:{}),...(after?{after}:{})});
  return query.size?root+'?'+query:root;
}
export function conferenceSlotCheckPath(scope:StaffConferenceScope,slotId:string,after?:string){
  const {school,year,cls}=staffConferenceScope.parse(scope);
  const id=schoolIdSchema.parse(slotId).toLowerCase();
  const query=new URLSearchParams({year,class:cls,...(after?{after:schoolIdSchema.parse(after)}:{})});
  return conferencePath(school)+'/'+id+'?'+query;
}
export function staffConferenceSlotLowerBound(slotId:string){
  const id=schoolIdSchema.parse(slotId).toLowerCase();
  const value=BigInt('0x'+id.replaceAll('-',''));
  if(value===0n)return null;
  // The native list uses PostgreSQL UUID byte ordering. A cursor is a wire UUID
  // rather than a record ID: the predecessor may not keep the target's variant.
  const hex=(value-1n).toString(16).padStart(32,'0');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
function schoolMinute(moment:number,zone:string){
  const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23',numberingSystem:'latn',calendar:'gregory'});
  const fields=Object.fromEntries(fmt.formatToParts(moment).map(({type,value})=>[type,value]));
  return fields.year+'-'+fields.month+'-'+fields.day+'T'+fields.hour+':'+fields.minute;
}
export type ConferenceOffsetChoice={offset:string;instant:number};
const minuteMillis=60_000,maximumWireOffset=18*60;
function conferenceOffsetMap(localDay:string,localTimes:string[],zone:string):Map<string,ConferenceOffsetChoice[]>|null{
  if(!day.safeParse(localDay).success||localTimes.some(time=>!clock.safeParse(time).success)||!timezone.safeParse(zone).success)return null;
  const targets=new Map(localTimes.map(time=>{
    const text=localDay+'T'+time+':00';
    return [text,{wall:Date.parse(text+'Z'),choices:[] as ConferenceOffsetChoice[]}] as const;
  }));
  const walls=Array.from(targets.values(),entry=>entry.wall);
  if(walls.some(value=>!Number.isFinite(value)))return null;
  const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',
    hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23',numberingSystem:'latn',calendar:'gregory'});
  const span=maximumWireOffset*minuteMillis;
  // A single ascending UTC interval proves all +/-18-hour whole-minute candidates.
  // Two same-day targets require at most 3,600 format calls, with one reused formatter.
  for(let instant=Math.min(...walls)-span;instant<=Math.max(...walls)+span;instant+=minuteMillis){
    const f=Object.fromEntries(fmt.formatToParts(instant).map(({type,value})=>[type,value]));
    const match=targets.get(f.year+'-'+f.month+'-'+f.day+'T'+f.hour+':'+f.minute+':'+f.second);
    if(!match)continue;
    const minutes=(match.wall-instant)/minuteMillis,abs=Math.abs(minutes);
    if(abs>maximumWireOffset)continue;
    match.choices.push({offset:(minutes<0?'-':'+')+String(Math.floor(abs/60)).padStart(2,'0')+':'+String(abs%60).padStart(2,'0'),instant});
  }
  return new Map(Array.from(targets,([target,{choices}])=>[target,choices] as const));
}
export function conferenceOffsetChoices(localDay:string,localTime:string,zone:string):ConferenceOffsetChoice[]|null{
  return conferenceOffsetMap(localDay,[localTime],zone)?.get(localDay+'T'+localTime+':00')??null;
}
export function conferenceOffsetChoicePair(localDay:string,start:string,end:string,zone:string){
  const options=conferenceOffsetMap(localDay,[start,end],zone);
  return options?{start:options.get(localDay+'T'+start+':00')!,end:options.get(localDay+'T'+end+':00')!}:null;
}
const deferConferenceProof=(run:()=>void,ms:number)=>{
  const timer=setTimeout(run,ms);
  return ()=>clearTimeout(timer);
};
export function scheduleConferenceOffsetProof<T>(read:()=>T,publish:(result:T)=>void,defer=deferConferenceProof){
  let active=true;
  const dispose=defer(()=>{
    if(!active)return;
    const result=read();
    if(active)publish(result);
  },180);
  return ()=>{active=false;dispose();};
}
export function conferencePlanForSchool(input:ConferencePlanForm,zone:string,year:{startsOn:string;endsOn:string},now=Date.now()):ConferencePlan|null{
  if(!timezone.safeParse(zone).success||input.day<year.startsOn||input.day>year.endsOn)return null;
  const startLocal=input.day+'T'+input.start,endLocal=input.day+'T'+input.end;
  const startsAt=startLocal+':00'+input.startOffset,endsAt=endLocal+':00'+(input.endOffset||input.startOffset);
  const a=Date.parse(startsAt),b=Date.parse(endsAt),min=60_000;
  if(!Number.isFinite(a)||!Number.isFinite(b)||a<=now||a>now+90*24*60*min||b-a<10*min||b-a>60*min)return null;
  if(schoolMinute(a,zone)!==startLocal||schoolMinute(b,zone)!==endLocal)return null;
  return {startsAt,endsAt,label:input.label,facilitatorLabel:input.facilitatorLabel};
}
export type StaffConferenceOperation='cancel'|'release-reservation';
export function conferenceOperationAllowed(slot:StaffConferenceSlot,operation:StaffConferenceOperation,mayRelease:boolean,now=Date.now()){
  return slot.state==='OPEN'&&slot.revision<Number.MAX_SAFE_INTEGER&&Date.parse(slot.startsAt)>now&&
    (operation==='cancel'?!slot.reserved:mayRelease&&slot.reserved);
}
export function sameConferenceSlot(left:StaffConferenceSlot,right:StaffConferenceSlot){
  return left.id===right.id&&left.revision===right.revision&&left.label===right.label&&left.timezone===right.timezone&&left.facilitatorLabel===right.facilitatorLabel&&
    Date.parse(left.startsAt)===Date.parse(right.startsAt)&&Date.parse(left.endsAt)===Date.parse(right.endsAt)&&left.state===right.state&&left.reserved===right.reserved;
}
