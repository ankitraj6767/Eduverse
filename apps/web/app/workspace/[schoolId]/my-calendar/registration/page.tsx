import { randomUUID } from 'node:crypto';
import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView,signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { linkedChildren } from '../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { IncompleteMyCalendarPage,NonAdvancingMyCalendarPage,myCalendarEvents } from '../../../../../lib/my-calendar-api';
import { MY_CALENDAR_PAGE,personalCalendarUrl } from '../../../../../lib/my-calendar-contracts';
import { getMemberEventCaps,IncompleteLinkedEventSeat,IncompleteOwnEventSeat,readMemberEventRegistration } from '../../../../../lib/member-event-registration-api';
import { memberEventQuery,memberEventUrl,type MemberEventChoice,type MemberEventStatus } from '../../../../../lib/member-event-registration-contracts';
import { openMemberEvent,sealMemberEvent } from '../../../../../lib/member-event-registration-ticket';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import { EventSeatConfirmation } from './confirmation';
import styles from './registration.module.css';

export const metadata:Metadata={title:'Event seat registration',robots:{index:false,follow:false},referrer:'no-referrer',
  formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';

function advancesPage(ids:readonly string[],after?:string) {
  let previous=after?.toLowerCase();
  for(const item of ids) {
    const id=item.toLowerCase();
    if(previous!==undefined&&id<=previous)return false;
    previous=id;
  }
  return true;
}

function Status({status}:{status:MemberEventStatus}){
  const active=status.registration?.state==='REGISTERED';
  return <dl>
    <dt>Seat status</dt><dd>{active?'Registered':status.registration?.state==='CANCELLED'?'Cancelled':'No registration recorded'}</dd>
    <dt>New registrations</dt><dd>{!status.enabled?'Not enabled for this event':!status.accepting?'Not open today':!status.seatAvailable?'No seats available':'Seats available now'}</dd>
    {status.opensOn&&status.closesOn&&<><dt>School-local registration window</dt>
      <dd><time dateTime={status.opensOn}>{status.opensOn}</time> through <time dateTime={status.closesOn}>{status.closesOn}</time></dd></>}
    <dt>School-local date</dt><dd><time dateTime={status.schoolToday}>{status.schoolToday}</time></dd>
  </dl>;
}
export default async function MemberEventRegistration({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=memberEventQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const caps=await academicView(getMemberEventCaps(token,school.id));
  if(!caps.canRegisterSelf&&!caps.canReadLinkedChildren)notFound();
  const choice=await openMemberEvent(key(),token,school.id,query.data.selection);
  if(!choice||choice.kind==='submit-register'||choice.kind==='submit-cancel')notFound();
  const self=choice.kind==='self'||choice.kind==='register'||choice.kind==='cancel';
  if(self&&!caps.canRegisterSelf)notFound();
  if((choice.kind==='children'||choice.kind==='child')&&!caps.canReadLinkedChildren)notFound();
  const linked=choice.kind==='children'||choice.kind==='child';
  const childAfter=choice.kind==='children'?choice.after:choice.kind==='child'?choice.childAfter:undefined;
  const children=linked?await academicView(linkedChildren(token,school.id,childAfter,CHILD_PAGE_SIZE+1,
    {requireCompleteResponse:true})):[];
  if(linked&&!advancesPage(children.map(({studentId})=>studentId),childAfter))notFound();
  const eligible=children.slice(0,CHILD_PAGE_SIZE);
  if(choice.kind==='child'&&!eligible.some(({studentId})=>studentId===choice.child))notFound();

  // The capability is only advisory. A native click on an encrypted event selector must still prove
  // that exact EVENT on the same page of the member's current authorized calendar.
  const calendar=await academicView(myCalendarEvents(token,school.id,choice.range)).catch((cause:unknown)=>{
    // A linked-child continuation requires proof of the exact advancing page.
    if(linked&&cause instanceof NonAdvancingMyCalendarPage)notFound();
    if(cause instanceof IncompleteMyCalendarPage)return null;
    throw cause;
  });
  if(!calendar)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Event seat registration">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="event-calendar-unverified">
      <h2 id="event-calendar-unverified">Published calendar dates could not be verified</h2>
      <p role="status">No current event or seat status is shown. This check did not change a seat.</p>
      <p className={styles.actions}>
        <a className="button secondary" href={memberEventUrl(school.id,query.data.selection)}>Retry this event check</a>
        <a href={personalCalendarUrl(school.id,choice.range)}>Back to school calendar</a>
      </p>
    </section>
  </HomeworkFrame>;
  const event=calendar.slice(0,MY_CALENDAR_PAGE).find((row)=>row.id===choice.event&&row.kind==='EVENT');
  if(!event)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Event seat registration">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="event-seat-unavailable">
      <h2 id="event-seat-unavailable">Event registration is no longer available from this calendar page</h2>
      <p><a href={personalCalendarUrl(school.id,choice.range)}>Back to school calendar</a></p>
    </section>
  </HomeworkFrame>;
  const proof={event:event.id,range:choice.range};
  const sign=(view:MemberEventChoice)=>sealMemberEvent(key(),token,school.id,view);
  const link=async(view:MemberEventChoice)=>memberEventUrl(school.id,await sign(view));
  const status=self||choice.kind==='child'?await academicView(readMemberEventRegistration(token,school.id,event.id,
    choice.kind==='child'?choice.child:undefined)).catch((cause:unknown)=>{
      const interrupted=(cause instanceof ApiError&&[502,503,504].includes(cause.status))||
        (cause instanceof DOMException&&cause.name==='TimeoutError');
      if(self&&cause instanceof IncompleteOwnEventSeat)return null;
      if(choice.kind==='self'&&interrupted)return null;
      if(choice.kind==='child'&&(interrupted||cause instanceof IncompleteLinkedEventSeat||
          (cause instanceof ApiError&&cause.status===429)))return null;
      throw cause;
    }):null;
  if(self&&!status)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Event seat registration">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="own-seat-status-unavailable">
      <h2 id="own-seat-status-unavailable">{choice.kind==='self'?'Your seat status is temporarily unavailable':'Your seat could not be verified for this review'}</h2>
      <p role="status">{choice.kind==='self'?'Try the same seat check again.':'Check the same review again before confirming.'} This will not register or cancel a seat.</p>
      <p className={styles.actions}>
        <a className="button secondary" href={memberEventUrl(school.id,query.data.selection)}>{choice.kind==='self'?'Retry my seat status':'Check this same seat review'}</a>
        <a href={personalCalendarUrl(school.id,choice.range)}>Back to school calendar</a>
      </p>
    </section>
  </HomeworkFrame>;
  if(choice.kind==='child'&&!status) {
    const chooser=await link({kind:'children',...proof,after:choice.childAfter});
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
      caption="Private school portal" title="Event seat registration">
      <RevalidatePrivatePage/>
      <section className="panel" aria-labelledby="linked-seat-status-unavailable">
        <h2 id="linked-seat-status-unavailable">Linked child seat status is temporarily unavailable</h2>
        <p role="status">Try the same read again. This will not register or cancel a seat.</p>
        <p className={styles.actions}>
          <a className="button secondary" href={memberEventUrl(school.id,query.data.selection)}>Retry linked child seat status</a>
          <a href={chooser}>Back to linked children</a>
          <a href={personalCalendarUrl(school.id,choice.range)}>Back to school calendar</a>
        </p>
      </section>
    </HomeworkFrame>;
  }
  const lastChild=eligible.at(-1);
  const [options,own,childrenUrl,nextChild,register,cancel,confirm]=await Promise.all([
    link({kind:'event',...proof}),
    caps.canRegisterSelf?link({kind:'self',...proof}):null,
    // The child detail already rechecked the selected child on this exact chooser page.
    caps.canReadLinkedChildren?link({kind:'children',...proof,...(choice.kind==='child'&&choice.childAfter?{after:choice.childAfter}:{})}):null,
    choice.kind==='children'&&lastChild&&children.length>eligible.length?link({kind:'children',...proof,after:lastChild.studentId}):null,
    choice.kind==='self'&&status?.canRegister?link({kind:'register',...proof}):null,
    choice.kind==='self'&&status?.canCancel?link({kind:'cancel',...proof}):null,
    choice.kind==='register'&&status?.canRegister?sign({kind:'submit-register',...proof,operation:randomUUID()}):
      choice.kind==='cancel'&&status?.canCancel&&status.registration?sign({kind:'submit-cancel',...proof,registration:status.registration.id,revision:0}):null,
  ]);
  const childLinks=choice.kind==='children'?await Promise.all(eligible.map(async({studentId,displayName})=>({displayName,
    url:await link({kind:'child',...proof,child:studentId,childAfter:choice.after})}))):[];
  const review=choice.kind==='register'||choice.kind==='cancel';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Event seat registration">
    <RevalidatePrivatePage/>
    <div className={styles.registration}>
      <p className={styles.actions}><a href={personalCalendarUrl(school.id,choice.range)}>Back to school calendar</a>
        {choice.kind!=='event'&&<a href={options}>Event registration options</a>}</p>
      <section className="panel" aria-labelledby="published-event"><h2 id="published-event">{event.title}</h2>
        <p><time dateTime={event.startsOn}>{event.startsOn}</time>{event.endsOn!==event.startsOn&&
          <> through <time dateTime={event.endsOn}>{event.endsOn}</time></>} · School-local event dates</p>
        <p>{event.classLabel?event.classLabel+' · Section '+event.section:'School-wide'}</p>
      </section>
      {choice.kind==='event'&&<section className="panel" aria-labelledby="event-seat-chooser"><h2 id="event-seat-chooser">Choose a seat view</h2>
        <p className={styles.actions}>
          {own&&<a className="button secondary" href={own}>View my seat</a>}
          {childrenUrl&&<a className="button secondary" href={childrenUrl}>Choose a linked child</a>}
        </p>
      </section>}
      {choice.kind==='children'&&<section className="panel" aria-labelledby="event-linked-child"><h2 id="event-linked-child">Choose a linked child</h2>
        {childLinks.length?<ul className="academic-list">{childLinks.map(({displayName,url})=><li key={url}>
          <strong>{displayName}</strong><a className="button secondary" href={url} aria-label={'View seat for '+displayName}>View seat</a>
        </li>)}</ul>:<p>No linked children are available on this page.</p>}
        {(choice.after||nextChild)&&<nav aria-label="Linked child pages" className="pagination">
          {choice.after&&childrenUrl&&<a href={childrenUrl}>First page</a>}{nextChild&&<a href={nextChild}>Next page</a>}
        </nav>}
      </section>}
      {status&&<section className="panel" aria-labelledby="event-seat-status"><h2 id="event-seat-status">
        {choice.kind==='register'?'Review registration':choice.kind==='cancel'?'Review cancellation':choice.kind==='child'?'Linked child seat':'My seat'}
      </h2>
        <Status status={status}/>
        {choice.kind==='child'&&childrenUrl&&<p>Read-only. <a href={childrenUrl}>Choose another linked child</a>.</p>}
        {register&&<a className="button secondary" href={register}>Review registration</a>}
        {cancel&&<a className="button secondary" href={cancel}>Review cancellation</a>}
        {review&&own&&<p><a href={own}>Back to current seat status</a></p>}
        {review&&(confirm?<><p>This only changes the seat for this event. It does not send an invitation or add an external calendar event.</p>
          <EventSeatConfirmation key={confirm} school={school.id} selection={confirm} cancel={choice.kind==='cancel'}/></>:
          <p>This change is no longer available. Check the current seat status.</p>)}
      </section>}
    </div>
  </HomeworkFrame>;
}
