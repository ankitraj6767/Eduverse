import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {exactEventPublication} from '../../../../../../lib/calendar-event-api';
import {CALENDAR_MANAGE,CALENDAR_READ,calendarAudience,calendarDay,calendarEventPublicationUrl,calendarEventUrl,calendarPublicationReturn} from '../../../../../../lib/calendar-event-contracts';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {eventPublicationRevision,UnverifiedEventPublication} from '../../../../../../lib/event-publication-check';
import {getEventCapacityCapability} from '../../../../../../lib/event-capacity-api';
import {EVENT_CAPACITY_GRANTS,eventCapacityGrants,eventCapacityPath} from '../../../../../../lib/event-capacity-contracts';
import {HomeworkFrame} from '../../../homework/frame';

export const metadata:Metadata={title:'Check calendar event publication',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const publicationQueryKeys=new Set(['on','revision','calendarFrom','calendarTo','calendarAfter']);

export default async function EventPublication({params,searchParams}:{
  params:Promise<{schoolId:string;eventId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,eventId}=await params;
  const event=schoolIdSchema.safeParse(eventId);
  const query=await searchParams;
  const on=calendarDay.safeParse(query.on);
  const revision=eventPublicationRevision(query.revision);
  if(!event.success||event.data!==event.data.toLowerCase()||!on.success||revision===null||
    Object.keys(query).some(k=>!publicationQueryKeys.has(k)))notFound();
  const {school,token}=await signedSchool(schoolId);
  if(![CALENDAR_MANAGE,CALENDAR_READ].some(grant=>school.permissions.includes(grant)))notFound();

  let verdict:Awaited<ReturnType<typeof exactEventPublication>>|null;
  try{verdict=await academicView(exactEventPublication(token,school.id,{event:event.data,on:on.data,revision}));}
  catch(error){
    if(!(error instanceof UnverifiedEventPublication||
      (error instanceof ApiError&&(error.status===429||error.status>=500))||
      (error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name))||error instanceof TypeError))throw error;
    verdict=null;
  }
  if(verdict?.kind==='absent')notFound();
  const mayOpenCapacity=verdict?.kind==='published'&&
    EVENT_CAPACITY_GRANTS.some(grant=>school.permissions.includes(grant))&&
    await getEventCapacityCapability(token,school.id,true).then(flags=>
      flags.schoolToday<on.data&&Object.values(eventCapacityGrants(school.permissions,flags)).some(Boolean)).catch(()=>false);
  const seats=mayOpenCapacity?eventCapacityPath(school.id,event.data)+'?'+new URLSearchParams({
    publicationOn:on.data,publicationRevision:String(revision),
  }):null;

  // Source dates/cursor are only same-school navigation, never exact native read inputs.
  const hint=calendarPublicationReturn(event.data,{from:query.calendarFrom,to:query.calendarTo,after:query.calendarAfter});
  const source=hint && (verdict?.kind!=='published'||(hint.from<=verdict.event.endsOn&&hint.to>=verdict.event.startsOn))?hint:undefined;
  const back=calendarEventUrl(school.id,source??{from:on.data,to:on.data});
  const retry=calendarEventPublicationUrl(school.id,event.data,on.data,revision,source);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Check calendar event publication">
    <p><a href={back}>{source?'Back to previous calendar view':'Back to calendar for this date'}</a></p>
    {verdict?.kind==='published'?<section className="panel" aria-labelledby="event-publication-title">
      <h2 id="event-publication-title">{verdict.event.title}</h2>
      <p role="status">Published at revision {verdict.event.revision}</p>
      <dl className="summary-grid">
        <div><dt>Configured audience</dt><dd>{calendarAudience(verdict.event)}</dd></div>
        {verdict.event.yearLabel&&<div><dt>Academic year</dt><dd>{verdict.event.yearLabel}</dd></div>}
        <div><dt>School-local dates</dt><dd><time dateTime={verdict.event.startsOn}>{verdict.event.startsOn}</time>
          {verdict.event.startsOn!==verdict.event.endsOn&&<> through <time dateTime={verdict.event.endsOn}>{verdict.event.endsOn}</time></>}</dd></div>
      </dl>
      <p>This checks the school’s saved calendar record. It does not confirm anyone’s access, registration, attendance or notification delivery.</p>
      <p><a href={retry}>Check this event again</a></p>
      {seats&&<p><a href={seats}>Open seat capacity for this event</a></p>}
    </section>:<section className="panel" aria-labelledby="event-publication-unverified">
      <h2 id="event-publication-unverified">{verdict?'The selected event publication has changed':'Event publication could not be verified'}</h2>
      <p role="status">{verdict?'No current published details are shown for the selected revision. Return to the calendar for the current record.':
        'No published details are shown. This check did not change the event.'}</p>
      {!verdict&&<p><a href={retry}>Retry this exact event check</a></p>}
    </section>}
  </HomeworkFrame>;
}
