import {z} from 'zod';
import {CALENDAR_EVENT_PAGE,calendarDay,calendarWindowSchema,type CalendarEvent} from './calendar-event-contracts.ts';
import {schoolIdSchema} from './contracts.ts';
import {termCalendarWindow} from './term-calendar-contracts.ts';

export const yearAgendaQuery=z.strictObject({
  year:schoolIdSchema,
  window:z.string().regex(/^(0|[1-9][0-9]{0,3})$/).transform(Number).optional(),
  page:z.string().max(1900).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/).optional(),
});
export const yearAgendaScope=z.strictObject({
  school:schoolIdSchema,year:schoolIdSchema,yearStart:calendarDay,yearEnd:calendarDay,
  from:calendarDay,to:calendarDay,
}).refine(({yearStart,yearEnd,from,to})=>yearStart<=from&&to<=yearEnd&&calendarWindowSchema.safeParse({from,to}).success);
export type YearAgendaScope=z.output<typeof yearAgendaScope>;

export function yearAgendaPath(school:string,year:string,index=0,page?:string){
  return '/workspace/'+school+'/curriculum/year-agenda?'+new URLSearchParams({
    year,...(index?{window:String(index)}:{}),...(page?{page}:{}),
  });
}
export function yearAgendaWindow(year:{startsOn:string;endsOn:string},index:number){
  if(!calendarDay.safeParse(year.startsOn).success||!calendarDay.safeParse(year.endsOn).success)return null;
  // The approved native inclusive range is at most a 366-day difference.
  return termCalendarWindow(year,year,index);
}

export class YearAgendaUnavailable extends Error {}
export function selectYearAgendaPage(rows:readonly CalendarEvent[],scope:YearAgendaScope,after?:string){
  let prior=after?.toLowerCase()??'';
  if(rows.length>CALENDAR_EVENT_PAGE+1)throw new YearAgendaUnavailable();
  for(const row of rows){
    const cursor=row.id.toLowerCase();
    if(cursor<=prior||row.startsOn>scope.to||row.endsOn<scope.from||
      (row.yearId===scope.year&&(row.startsOn<scope.yearStart||row.endsOn>scope.yearEnd)))throw new YearAgendaUnavailable();
    prior=cursor;
  }
  // Sibling-year rows may fill this native page. The cursor is the last
  // raw scanned row, never a last matching item or the unshown lookahead.
  const segment=rows.slice(0,CALENDAR_EVENT_PAGE);
  return {
    items:segment.filter(row=>row.yearId===scope.year).map(row=>({
      id:row.id,title:row.title,kind:row.kind,state:row.state,startsOn:row.startsOn,endsOn:row.endsOn,
      audience:row.classId?'Class-specific':'School-wide',
    })),
    nextAfter:rows.length>CALENDAR_EVENT_PAGE?segment.at(-1)?.id:undefined,
  };
}
