import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {CALENDAR_MANAGE,CALENDAR_READ,calendarEventUrl,calendarWindowSchema} from '../../../../../lib/calendar-event-contracts';
import {getCalendarEventCapacityContext,readCalendarEventCapacity} from '../../../../../lib/event-capacity-api';
import {eventCapacityId,eventCapacityPath} from '../../../../../lib/event-capacity-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {eventCapacityAccess} from '../access';
import {CapacityForm} from '../form';

export const metadata:Metadata={title:'Exact event seat capacity',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactEventCapacity({params,searchParams}:{params:Promise<{schoolId:string;eventId:string}>;
  searchParams?:Promise<Record<string,string|string[]|undefined>>}){
  const {schoolId,eventId}=await params;
  const parsed=eventCapacityId.safeParse(eventId);
  if(!parsed.success)notFound();
  const {school,token,grants,schoolToday}=await eventCapacityAccess(schoolId);
  const scope={school:school.id,event:parsed.data};
  const event=await academicView(getCalendarEventCapacityContext(token,scope));
  const config=grants.canRead?await academicView(readCalendarEventCapacity(token,scope)):null;
  const conflictingWindow=config?.closesOn!=null&&config.closesOn>=event.startsOn;
  const today=(conflictingWindow?undefined:config?.schoolToday)??schoolToday;
  // Return hints only restore the calendar view; they never affect event scope.
  const query=await searchParams;
  const window=calendarWindowSchema.safeParse({from:query?.calendarFrom,to:query?.calendarTo,after:query?.calendarAfter});
  const calendarBack=[CALENDAR_READ,CALENDAR_MANAGE].some(permission=>school.permissions.includes(permission))&&window.success&&
    (!window.data.after||(window.data.after===window.data.after.toLowerCase()&&window.data.after<event.eventId))
    ? calendarEventUrl(school.id,window.data) : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Exact event seat capacity">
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
