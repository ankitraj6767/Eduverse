import {z} from 'zod';
import {WEEKDAYS} from './curriculum-contracts.ts';

export const MAX_PREFLIGHT_TERMS=6, TERM_LIST_LIMIT=100, PERIOD_LIST_LIMIT=500;
const id=z.uuid().transform(value=>value.toLowerCase());
const scope=z.object({year:id,class:id,term:id});
const clock=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const weekday=z.enum(['1','2','3','4','5','6','7']);
const fields={weekday,startsAt:clock,endsAt:clock};
export const timetableProposal=z.strictObject(fields).refine(({startsAt,endsAt})=>startsAt<endsAt);
export const preflightQuery=scope.extend({weekday:weekday.optional(),startsAt:clock.optional(),endsAt:clock.optional()}).strict()
  .refine(({weekday,startsAt,endsAt})=>weekday===undefined&&startsAt===undefined&&endsAt===undefined||
    z.object(fields).safeParse({weekday,startsAt,endsAt}).success);
export type TimetableProposal=z.output<typeof timetableProposal>;
export type TimetableTermScope=z.output<typeof scope>;
export type TermWindow={startsOn:string;endsOn:string};

export function schoolTimetablePath(school:string,value:TimetableTermScope,proposal?:TimetableProposal,preflight=false){
  const checked=scope.parse(value);
  const time=proposal===undefined?{}:timetableProposal.parse(proposal);
  return '/workspace/'+id.parse(school)+'/timetable'+(preflight?'/preflight':'')+'?'+new URLSearchParams({...checked,...time});
}

// The common inclusive term window must actually contain this ISO weekday.
export function windowsShareWeekday(a:TermWindow,b:TermWindow,weekday:TimetableProposal['weekday']){
  const from=a.startsOn>b.startsOn?a.startsOn:b.startsOn,to=a.endsOn<b.endsOn?a.endsOn:b.endsOn;
  if(from>to)return false;
  const start=new Date(from+'T00:00:00Z'),end=new Date(to+'T00:00:00Z');
  const days=Math.floor((end.getTime()-start.getTime())/86_400_000);
  const iso=start.getUTCDay()||7;
  return (Number(weekday)+7-iso)%7<=days;
}
export const weekdayLabel=(day:TimetableProposal['weekday'])=>WEEKDAYS[Number(day)-1];
