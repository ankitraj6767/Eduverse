import {classAgendaDay,classAgendaRangeAllowed,type ClassAgenda,type ClassAgendaRange} from './class-agenda-contracts.ts';

export type ClassAgendaLayout='day'|'week';
type Year={startsOn:string;endsOn:string};
const DAY_MS=86_400_000;
// UTC is only a neutral arithmetic surrogate for the selected civil date. No event is converted to UTC.
const civilDayNumber=(day:string)=>Date.parse(day+'T00:00:00Z')/DAY_MS;

export function classAgendaLayoutRange(view:ClassAgendaLayout,anchor:unknown,year:Year):ClassAgendaRange|null {
  const parsed=classAgendaDay.safeParse(anchor);
  if(!parsed.success)return null;
  const from=parsed.data;
  if(!classAgendaRangeAllowed({from,to:from},year))return null;
  if(view==='day')return {from,to:from};
  const last=Math.min(civilDayNumber(from)+6,civilDayNumber(year.endsOn));
  const to=new Date(last*DAY_MS).toISOString().slice(0,10);
  return {from,to};
}

type SourceState='complete'|'limited'|'unavailable';
function sourceState(source:{truncated:boolean}|null):SourceState {
  return source===null?'unavailable':source.truncated?'limited':'complete';
}

export function arrangeClassAgendaDays(agenda:ClassAgenda){
  const calendar=sourceState(agenda.calendar), exams=sourceState(agenda.exams);
  const calendarItems=agenda.calendar?.items??[], examItems=agenda.exams?.items??[];
  // Only expose the part of an authorized multi-day entry inside the exact requested dates.
  // List it once instead of repeating dated content in every section.
  const spanning=calendarItems.filter(({startsOn,endsOn})=>startsOn!==endsOn).map(({id,title,kind,startsOn,endsOn})=>({
    id,title,kind,from:startsOn<agenda.from?agenda.from:startsOn,to:endsOn>agenda.to?agenda.to:endsOn,
  }));
  const first=civilDayNumber(agenda.from), last=civilDayNumber(agenda.to);
  if(!Number.isInteger(first)||!Number.isInteger(last)||last<first||last-first>6)throw new RangeError('Expected a narrow class agenda range');
  const days=Array.from({length:last-first+1},(_,index)=>{
    const date=new Date((first+index)*DAY_MS).toISOString().slice(0,10);
    const dated=calendarItems.filter(({startsOn,endsOn})=>startsOn===date&&endsOn===date);
    const timed=examItems.filter(({examOn})=>examOn===date);
    const hasSpan=spanning.some(({from,to})=>from<=date&&date<=to);
    const availability=dated.length||timed.length||hasSpan?'hasEntries':
      calendar==='complete'&&exams==='complete'?'verifiedEmpty':'unknown';
    return {date,dated,timed,hasSpan,availability};
  });
  return {calendar,exams,spanning,days};
}
