import {z} from 'zod';

export const STAFF_TIME_SELF='staff_time.self';
export const staffTimeSchool=z.uuid();
export const staffTimeDate=z.iso.date();
export const staffTimeAction=z.enum(['CHECK_IN','CHECK_OUT']);
export const staffTimeZone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/)
  .refine((timeZone)=>{try{new Intl.DateTimeFormat('en',{timeZone});return true;}catch{return false;}});
const instant=z.iso.datetime({offset:true}).refine((value)=>Number.isFinite(Date.parse(value)));

export function staffTimeLocalDate(value:string,timeZone:string) {
  const parts=new Intl.DateTimeFormat('en-US',{timeZone,calendar:'gregory',numberingSystem:'latn',year:'numeric',month:'2-digit',day:'2-digit'})
    .formatToParts(new Date(value));
  const by=(name:string)=>parts.find(({type})=>type===name)?.value;
  return by('year')+'-'+by('month')+'-'+by('day');
}
export function staffTimeLocalClock(value:string,timeZone:string) {
  return new Intl.DateTimeFormat('en-GB',{timeZone,numberingSystem:'latn',hour:'2-digit',minute:'2-digit',second:'2-digit',
    hourCycle:'h23',timeZoneName:'shortOffset'}).format(new Date(value));
}

export const staffTimeCapability=z.strictObject({enabled:z.literal(true),schoolToday:staffTimeDate,timezone:staffTimeZone});
export const staffTimeRecord=z.strictObject({
  id:z.uuid(),day:staffTimeDate,timezone:staffTimeZone,state:z.enum(['OPEN','CLOSED']),
  checkedInAt:instant,checkedOutAt:instant.nullable(),
}).refine((row)=>(row.state==='OPEN')===(row.checkedOutAt===null)&&
  staffTimeLocalDate(row.checkedInAt,row.timezone)===row.day&&
  (!row.checkedOutAt||(staffTimeElapsedNanoseconds(row.checkedInAt,row.checkedOutAt)!==null&&staffTimeLocalDate(row.checkedOutAt,row.timezone)===row.day)));
// Parse whole seconds with their explicit offsets, then preserve the recorded
// fraction so a sub-millisecond boundary cannot add a full minute.
const recordedFraction=/\.(\d+)(?=(?:Z|[+-]\d{2}:\d{2})$)/;
function staffTimeEpochNanoseconds(value:string) {
  const fraction=recordedFraction.exec(value)?.[1]??'';
  if(fraction.length>9)return null;
  const whole=Date.parse(value.replace(recordedFraction,''));
  return Number.isFinite(whole)?BigInt(whole)*1_000_000n+BigInt(fraction.padEnd(9,'0')):null;
}

function staffTimeElapsedNanoseconds(from:string,to:string) {
  const start=staffTimeEpochNanoseconds(from),end=staffTimeEpochNanoseconds(to);
  return start===null||end===null||end<start?null:end-start;
}

export function staffTimeRecordedInterval(record:Pick<z.output<typeof staffTimeRecord>,'checkedInAt'|'checkedOutAt'>) {
  if(record.checkedOutAt===null)return null;
  const elapsed=staffTimeElapsedNanoseconds(record.checkedInAt,record.checkedOutAt);
  if(elapsed===null)return null;
  const minutes=Number(elapsed/60_000_000_000n);
  if(minutes===0)return 'Less than 1 minute';
  const hours=Math.floor(minutes/60), remainder=minutes%60;
  return [hours?hours+(hours===1?' hour':' hours'):null,
    remainder?remainder+(remainder===1?' minute':' minutes'):null].filter(Boolean).join(' ');
}

export const staffTimeReceipt=z.strictObject({id:z.uuid(),operationId:z.uuid(),day:staffTimeDate,action:staffTimeAction,occurredAt:instant});
export const staffTimeRecordedQuery=z.strictObject({view:z.literal('recorded'),day:staffTimeDate.optional()});
export const staffTimeRecordedDates=z.strictObject({schoolToday:staffTimeDate,days:z.array(staffTimeDate).max(31)})
  .refine(({schoolToday,days})=>days.every((day,index)=>staffTimeDateAllowed(day,schoolToday)&&(index===0||day<days[index-1]!)));
export const staffTimeQuery=z.strictObject({day:staffTimeDate.optional()});
export const staffTimeAttempt=z.strictObject({
  school:staffTimeSchool,day:staffTimeDate,timezone:staffTimeZone,action:staffTimeAction,operationId:z.uuid(),entry:z.uuid().nullable(),
}).refine(({action,entry})=>(action==='CHECK_IN')===(entry===null));
export type StaffTimeAttempt=z.output<typeof staffTimeAttempt>;
export type StaffTimeAction=z.output<typeof staffTimeAction>;

export function oldestStaffTimeDay(today:string) {
  const date=new Date(staffTimeDate.parse(today)+'T00:00:00Z');
  date.setUTCDate(date.getUTCDate()-30);
  return date.toISOString().slice(0,10);
}
export function staffTimeDateAllowed(day:string,today:string) {
  return staffTimeDate.safeParse(day).success&&day<=today&&day>=oldestStaffTimeDay(today);
}
export function staffTimePath(school:string) {
  return '/workspace/'+staffTimeSchool.parse(school)+'/my-staff-time';
}
export function staffTimeReceiptMatches(attempt:StaffTimeAttempt,receipt:z.output<typeof staffTimeReceipt>) {
  return receipt.operationId===attempt.operationId&&receipt.day===attempt.day&&receipt.action===attempt.action&&
    (attempt.entry===null||attempt.entry===receipt.id)&&staffTimeLocalDate(receipt.occurredAt,attempt.timezone)===attempt.day;
}
