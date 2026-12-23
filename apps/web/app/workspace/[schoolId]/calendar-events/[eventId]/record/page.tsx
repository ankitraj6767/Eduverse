import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../lib/api';
import {sessionToken} from '../../../../../../lib/auth';
import {calendarRecordScope,currentCalendarRecordSchool,readCalendarRecord,type CalendarRecord} from '../../../../../../lib/staff-calendar-record';
import {calendarAudience,calendarEventUrl} from '../../../../../../lib/calendar-event-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check exact staff calendar record',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const statuses={DRAFT:'Draft',PUBLISHED:'Published',CANCELLED:'Cancelled'};
export default async function CalendarRecordPage({params,searchParams}:{
 params:Promise<{schoolId:string;eventId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const scope=calendarRecordScope.safeParse(await params);
 if(!scope.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const school=await currentCalendarRecordSchool(token,scope.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 let row:CalendarRecord|null=null;
 try{row=await readCalendarRecord(token,scope.data);}
 catch(error){if(error instanceof ApiError&&error.status===401)redirect('/workspace');
  if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
 }
 const current=await currentCalendarRecordSchool(token,scope.data).catch(()=>null);
 if(!current||await sessionToken()!==token)notFound();
 const base=calendarEventUrl(scope.data.schoolId),exact=base+'/'+scope.data.eventId+'/record';
 return <HomeworkFrame schoolId={current.id} schoolName={current.displayName} caption="Private staff calendar" title="Check exact calendar record" beforeMain={<RetainedReportGuard/>}>
  <p><a href={base}>Back to school calendar</a></p>
  {row?<section className="panel" aria-labelledby="exact-calendar-record">
   <h2 id="exact-calendar-record">{row.title}</h2>
   <p role="status">{statuses[row.state]} · Recorded revision {row.revision}</p>
   <dl className="summary-grid">
    <div><dt>Kind</dt><dd>{row.kind==='EVENT'?'Event':'Closure'}</dd></div>
    <div><dt>Configured audience</dt><dd>{calendarAudience(row)}</dd></div>
    <div><dt>Academic year</dt><dd>{row.yearLabel}</dd></div>
    <div><dt>School-local dates</dt><dd><time dateTime={row.startsOn}>{row.startsOn}</time>{row.startsOn!==row.endsOn&&<> to <time dateTime={row.endsOn}>{row.endsOn}</time></>}</dd></div>
   </dl>
   <p>This is a read-only observation of the currently saved exact staff record. It does not establish family access, registration, actual closure effect, attendance or notification delivery. It does not change the record.</p>
  </section>:<p role="status">The exact calendar record could not be verified. No record details are shown.</p>}
  <p><a href={exact}>Check this exact calendar record again</a></p>
 </HomeworkFrame>;
}
