import {z} from 'zod';

export const CLASS_AGENDA_LIMIT=50;
export const CLASS_AGENDA_DAYS=31;
export const classAgendaDay=z.iso.date().refine((v)=>v>='1900-01-01'&&v<='9999-12-31');
const id=z.uuid();
const timezone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/);
const hhmm=z.string().regex(/^(?:[01]\d|2[0-3]):[0-5]\d$/);
const title=z.string().min(1).max(200);
export const classAgendaScope=z.strictObject({school:id,year:id,cls:id});
export const classAgendaRange=z.strictObject({from:classAgendaDay,to:classAgendaDay});
export const classAgendaQuery=z.strictObject({selection:z.string().min(30).max(1900),
  from:z.unknown().optional(),to:z.unknown().optional(),view:z.enum(['day','week']).optional(),on:z.unknown().optional()});
export const agendaCalendarItem=z.strictObject({id,title,kind:z.enum(['EVENT','CLOSURE']),startsOn:classAgendaDay,endsOn:classAgendaDay})
  .refine(({startsOn,endsOn})=>startsOn<=endsOn);
export const agendaExamItem=z.strictObject({id,title,examOn:classAgendaDay,startsAt:hhmm,endsAt:hhmm})
  .refine(({startsAt,endsAt})=>startsAt<endsAt);
function boundedSource<S extends z.ZodType<{id:string}>>(row:S){
  return z.strictObject({items:z.array(row).max(CLASS_AGENDA_LIMIT),truncated:z.boolean()})
    .refine(({items,truncated})=>(!truncated||items.length===CLASS_AGENDA_LIMIT)&&
      new Set(items.map((entry)=>entry.id)).size===items.length);
}
export const classAgenda=z.strictObject({
  from:classAgendaDay,to:classAgendaDay,timezone,calendar:boundedSource(agendaCalendarItem).nullable(),exams:boundedSource(agendaExamItem).nullable(),
});
export type ClassAgenda=z.output<typeof classAgenda>;
export type ClassAgendaScope=z.output<typeof classAgendaScope>;
export type ClassAgendaRange=z.output<typeof classAgendaRange>;

const utc=(value:string)=>Date.parse(value+'T00:00:00Z');
export function classAgendaRangeAllowed(range:ClassAgendaRange,year:{startsOn:string;endsOn:string}) {
  const parsed=classAgendaRange.safeParse(range);
  if(!parsed.success)return false;
  const {from,to}=parsed.data;
  return year.startsOn<=from&&from<=to&&to<=year.endsOn&&Number.isInteger((utc(to)-utc(from))/86_400_000)&&
    (utc(to)-utc(from))/86_400_000<CLASS_AGENDA_DAYS;
}
export function classAgendaPath(school:string,selection:string) {
  return '/workspace/'+id.parse(school)+'/academics/class-agenda?'+new URLSearchParams({selection});
}

function ordered(keys:readonly string[]) {return keys.every((key,index)=>index===0||keys[index-1]<key);}
export function exactClassAgenda(value:ClassAgenda,range:ClassAgendaRange) {
  const {from,to}=range;
  if(value.from!==from||value.to!==to)return false;
  if(value.calendar){
    const rows=value.calendar.items;
    if(rows.some(({startsOn,endsOn})=>startsOn>to||endsOn<from)||
      !ordered(rows.map(({startsOn,endsOn,id})=>[startsOn<from?from:startsOn,startsOn,endsOn,id].join('|'))))return false;
  }
  if(value.exams){
    const rows=value.exams.items;
    if(rows.some(({examOn})=>examOn<from||examOn>to)||
      !ordered(rows.map(({examOn,startsAt,id})=>[examOn,startsAt,id].join('|'))))return false;
  }
  return true;
}
