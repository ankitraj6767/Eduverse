import {z} from 'zod';

export const OWN_CONFERENCE_GRANT='conferences.slots.assigned';
export const OWN_CONFERENCE_PAGE=20;
const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const label=(max:number)=>z.string().min(1).max(max).refine(value=>value===value.trim()&&!/[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value));
const zone=z.string().min(1).max(64).regex(/^[A-Za-z0-9_+./:-]+$/);
const minute=z.iso.datetime({offset:true}).refine(value=>value.length<=48&&/T[0-9]{2}:[0-9]{2}(?::00(?:\.0{1,9})?)?(?:Z|[+-][0-9]{2}:[0-9]{2})$/.test(value)&&Number.isFinite(Date.parse(value))&&Date.parse(value)%60_000===0);
export const ownConferenceQuery=z.strictObject({year:id,class:id,after:id.optional()});
export const ownConferenceScope=z.strictObject({schoolId:id,yearId:id,classId:id});
export type OwnConferenceScope=z.output<typeof ownConferenceScope>;
export const ownConferenceMembership=z.strictObject({
  id,slug:z.string().max(63).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/),displayName:label(160),
  permissions:z.array(z.string().min(1).max(80)).max(512).refine(values=>new Set(values).size===values.length),
});
export type OwnConferenceMembership=z.output<typeof ownConferenceMembership>;
export const ownConferenceAssignment=z.strictObject({
  yearId:id,classId:id,yearLabel:label(100),label:label(100),section:label(80),
  startsOn:z.iso.date(),endsOn:z.iso.date(),attendanceAvailable:z.boolean(),canMarkAttendance:z.boolean(),
}).refine(row=>row.startsOn<=row.endsOn);
export type OwnConferenceAssignment=z.output<typeof ownConferenceAssignment>;
export const ownConferenceCapability=z.strictObject({canPlanForOthers:z.boolean(),timezone:zone});
const slot=z.strictObject({id,label:label(120),facilitatorLabel:label(120),startsAt:minute,endsAt:minute,timezone:zone,
  state:z.enum(['OPEN','CANCELLED']),revision:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),reserved:z.boolean(),
}).refine(row=>{
  const duration=Date.parse(row.endsAt)-Date.parse(row.startsAt);
  return duration>=600_000&&duration<=3_600_000&&(row.state!=='CANCELLED'||!row.reserved);
});
export function ownConferencePath(raw:OwnConferenceScope,after?:string){
  const scope=ownConferenceScope.parse(raw),query=ownConferenceQuery.parse({year:scope.yearId,class:scope.classId,...(after!==undefined?{after}:{})});
  return '/workspace/'+scope.schoolId+'/my-classes/conference-schedule?'+new URLSearchParams({year:query.year,class:query.class,...(query.after?{after:query.after}:{})});
}
export function ownConferenceApiPath(raw:OwnConferenceScope,after?:string){
  const s=ownConferenceScope.parse(raw),q=new URLSearchParams({limit:String(OWN_CONFERENCE_PAGE+1),...(after!==undefined?{after:id.parse(after)}:{})});
  return '/api/v1/schools/'+s.schoolId+'/academic-years/'+s.yearId+'/classes/'+s.classId+'/my-conference-slots?'+q;
}
export function parseOwnConferencePage(raw:unknown,after?:string){
  let previous=after===undefined?undefined:id.parse(after);
  const rows=z.array(slot).max(OWN_CONFERENCE_PAGE+1).parse(raw);
  for(const row of rows){if(previous!==undefined&&row.id<=previous)throw Error('Unverified own conference order');previous=row.id;}
  const page=rows.slice(0,OWN_CONFERENCE_PAGE);
  // IDs are only pagination evidence; do not retain labels, facilitator names or revisions.
  const slots=page.map(row=>({startsAt:new Date(row.startsAt).toISOString(),endsAt:new Date(row.endsAt).toISOString(),
    timezone:row.timezone,state:row.state==='CANCELLED'?'Cancelled':row.reserved?'Recorded reserved':'Recorded open'}))
    .sort((a,b)=>a.startsAt.localeCompare(b.startsAt)||a.endsAt.localeCompare(b.endsAt));
  return {slots,next:rows.length>OWN_CONFERENCE_PAGE?page.at(-1)?.id:undefined};
}
