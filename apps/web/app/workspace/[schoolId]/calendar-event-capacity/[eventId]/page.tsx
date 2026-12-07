import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {CALENDAR_MANAGE,CALENDAR_READ,calendarDay,calendarEventUrl,calendarWindowSchema} from '../../../../../lib/calendar-event-contracts';
import {exactEventPublication} from '../../../../../lib/calendar-event-api';
import {ApiError} from '../../../../../lib/api';
import {eventPublicationRevision,UnverifiedEventPublication} from '../../../../../lib/event-publication-check';
import {getCalendarEventCapacityContext,readCalendarEventCapacity} from '../../../../../lib/event-capacity-api';
import {eventCapacityId,eventCapacityPath} from '../../../../../lib/event-capacity-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {eventCapacityAccess} from '../access';
import {CapacityForm} from '../form';

export const metadata:Metadata={title:'Exact event seat capacity',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
const temporarilyUnavailable=(error:unknown)=>
  (error instanceof ApiError&&(error.status===429||(error.status>=500&&error.status<=599)))||
  (error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name))||
  (error instanceof TypeError&&error.message==='fetch failed'&&error.cause instanceof Error);
export default async function ExactEventCapacity({params,searchParams}:{params:Promise<{schoolId:string;eventId:string}>;
  searchParams?:Promise<Record<string,string|string[]|undefined>>}){
  const {schoolId,eventId}=await params;
  const parsed=eventCapacityId.safeParse(eventId);
  if(!parsed.success)notFound();
  const query=await searchParams;
  let publication:{on:string;revision:number}|null=null;
  if(query&&('publicationOn' in query||'publicationRevision' in query)){
    const on=calendarDay.safeParse(query.publicationOn),revision=eventPublicationRevision(query.publicationRevision);
    if(!on.success||revision===null||eventId!==parsed.data||
      Object.keys(query).some(key=>key!=='publicationOn'&&key!=='publicationRevision'))notFound();
    publication={on:on.data,revision};
  }
  const {school,token,grants,schoolToday}=await eventCapacityAccess(schoolId);
  const scope={school:school.id,event:parsed.data};
  const calendarStaff=[CALENDAR_READ,CALENDAR_MANAGE].some(permission=>school.permissions.includes(permission));
  const unavailable=(back:string)=><HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Exact event seat capacity">
    <p role="status">The checked event publication could not be confirmed. No seat details are shown.</p>
    <p><a href={back}>Back to event publication check</a></p>
  </HomeworkFrame>;
  let publicationBack:string|null=null;
  if(publication){
    if(!calendarStaff)notFound();
    publicationBack=calendarEventUrl(school.id)+'/'+scope.event+'/publication?'+new URLSearchParams({
      on:publication.on,revision:String(publication.revision),
    });
    if(publication.on<=schoolToday)return unavailable(publicationBack);
    const verified=await academicView(exactEventPublication(token,school.id,{event:scope.event,...publication})).catch((error:unknown)=>{
      if(error instanceof UnverifiedEventPublication||temporarilyUnavailable(error))return null;
      throw error;
    });
    if(verified?.kind!=='published')return unavailable(publicationBack);
  }
  // Return hints only restore the calendar view; they never affect event scope.
  const window=calendarWindowSchema.safeParse({from:query?.calendarFrom,to:query?.calendarTo,after:query?.calendarAfter});
  const source=calendarStaff&&window.success&&
    (!window.data.after||(window.data.after===window.data.after.toLowerCase()&&window.data.after<scope.event))?window.data:null;
  const calendarBack=source?calendarEventUrl(school.id,source):null;
  let event:Awaited<ReturnType<typeof getCalendarEventCapacityContext>>;
  let config:Awaited<ReturnType<typeof readCalendarEventCapacity>>|null=null;
  try{
    event=await academicView(getCalendarEventCapacityContext(token,scope));
    if(publicationBack&&event.startsOn!==publication?.on)return unavailable(publicationBack);
    if(grants.canRead)config=await academicView(readCalendarEventCapacity(token,scope));
  }catch(error){
    if(!temporarilyUnavailable(error))throw error;
    const retryQuery=publication?new URLSearchParams({publicationOn:publication.on,publicationRevision:String(publication.revision)}):
      source?new URLSearchParams({calendarFrom:source.from,calendarTo:source.to,
        ...(source.after?{calendarAfter:source.after}:{})}):null;
    const retry=eventCapacityPath(school.id,scope.event)+(retryQuery?'?'+retryQuery:'');
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Exact event seat capacity">
      <p role="status">Seat details could not be loaded. No registration settings are shown.</p>
      <p><a href={retry}>Retry this exact event</a></p>
      {publicationBack&&<p><a href={publicationBack}>Back to event publication check</a></p>}
      {calendarBack&&<p><a href={calendarBack}>Back to school calendar</a></p>}
    </HomeworkFrame>;
  }
  const conflictingWindow=config?.closesOn!=null&&config.closesOn>=event.startsOn;
  const today=(conflictingWindow?undefined:config?.schoolToday)??schoolToday;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Exact event seat capacity">
    {publicationBack&&<p><a href={publicationBack}>Back to event publication check</a></p>}
    {calendarBack&&<p><a href={calendarBack}>Back to school calendar</a></p>}
    <p><a href={eventCapacityPath(school.id)}>Open another known event</a></p>
    <section className="panel" aria-labelledby="capacity-exact-heading">
      <h2 id="capacity-exact-heading">{event.title}</h2>
      <p>Published event · Starts <time dateTime={event.startsOn}>{event.startsOn}</time> · School date <time dateTime={today}>{today}</time></p>
      <p className="hint">Event ID: {event.eventId}</p>
      {conflictingWindow?<p role="alert">Registration details could not be verified against this event date. Reload the event before relying on them.</p>:<>
        {config&&(config.capacity!==null?
          <dl className="summary-grid">
            <div><dt>Occupied seats</dt><dd>{config.reserved} of {config.capacity}</dd></div>
            <div><dt>Intake setting</dt><dd>{config.enabled?'Enabled during the registration window':'Disabled'}</dd></div>
            <div><dt>Inclusive window</dt><dd>{config.opensOn} to {config.closesOn}</dd></div>
            <div><dt>Capacity revision</dt><dd>{config.revision}</dd></div>
          </dl>:
          <p>No seat registration settings have been created. Capacity revision: 0.</p>)}
        {grants.canManage&&(today<event.startsOn?
          <CapacityForm key={config?.revision??'manage-only'} scope={scope} event={event} config={config} schoolToday={today}/>:
          <p>This event has started. Its registration settings can no longer be edited.</p>)}
      </>}
    </section>
  </HomeworkFrame>;
}
