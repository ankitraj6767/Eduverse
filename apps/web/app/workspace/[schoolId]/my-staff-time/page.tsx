import {randomUUID} from 'node:crypto';
import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {memberships} from '../../../../lib/api';
import {key} from '../../../../lib/auth';
import {ownRecordedStaffTime,ownRecordedTimeUnavailable,ownStaffTimeCapability,ownStaffTimeDay} from '../../../../lib/my-staff-time-api';
import {STAFF_TIME_SELF,oldestStaffTimeDay,staffTimeDateAllowed,staffTimeLocalClock,staffTimePath,staffTimeRecordedInterval,staffTimeQuery,staffTimeRecordedQuery,staffTimeSchool,type StaffTimeAction} from '../../../../lib/my-staff-time-contracts';
import {ownStaffTimeSession} from '../../../../lib/my-staff-time-session';
import {sealOwnStaffTime} from '../../../../lib/my-staff-time-ticket';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import {StaffTimeReview} from './review';
import styles from './time.module.css';

export const metadata:Metadata={title:'My staff time',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function MyStaffTimePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const selectedSchool=staffTimeSchool.safeParse((await params).schoolId);
  if(!selectedSchool.success)notFound();
  const session=await ownStaffTimeSession();
  if(!session)redirect('/workspace');
  const school=(await academicView(memberships(session.token))).find((entry)=>entry.id===selectedSchool.data);
  if(!school?.permissions.includes(STAFF_TIME_SELF))notFound();
  const raw=await searchParams;
  if(raw.view==='recorded'||(Array.isArray(raw.view)&&raw.view.includes('recorded'))){
    const recorded=staffTimeRecordedQuery.safeParse(raw);
    if(!recorded.success)notFound();
    return recordedStaffTimePage(school,session.token,recorded.data.day);
  }
  const caps=await academicView(ownStaffTimeCapability(session.token,school.id));
  const query=staffTimeQuery.safeParse(raw);
  const day=query.success?(query.data.day??caps.schoolToday):null;
  const allowed=!!day&&staffTimeDateAllowed(day,caps.schoolToday);
  const current=day===caps.schoolToday;
  const record=allowed&&day?await academicView(ownStaffTimeDay(session.token,school.id,day)):null;
  // An empty or open day can race the independently read school clock. Verify
  // it again before offering either review, not just when the day was empty.
  const reviewAction:StaffTimeAction|null=allowed&&current?
    !record?'CHECK_IN':record.state==='OPEN'&&record.timezone===caps.timezone?'CHECK_OUT':null : null;
  const checkedClock=reviewAction?await academicView(ownStaffTimeCapability(session.token,school.id)):null;
  const clockChanged=checkedClock!==null&&(checkedClock.schoolToday!==caps.schoolToday||checkedClock.timezone!==caps.timezone);
  const interval=record?.state==='CLOSED'?staffTimeRecordedInterval(record):null;
  const action=clockChanged?null:reviewAction;
  const ticket=action&&day?await sealOwnStaffTime(key(),session.binding,{
    school:school.id,day,timezone:caps.timezone,action,operationId:randomUUID(),entry:record?.id??null,
  }):null;
  const root=staffTimePath(school.id);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school workspace" title="My staff time">
    <RevalidatePrivatePage/>
    <p>Review and record your own check-in or check-out. This page does not track your device or location, calculate payroll, or record absence.</p>
    <section className="panel" aria-labelledby="time-choose">
      <h2 id="time-choose">Choose an exact school date</h2>
      {clockChanged?<p>The school date or timezone changed while checking this record.</p>:
        <p>School today is <time dateTime={caps.schoolToday}>{caps.schoolToday}</time> ({caps.timezone}). You can view today or one of the previous 30 school dates.</p>}
      {clockChanged?<a href={root} className="button secondary">Check the current school date</a>:
        <form action={root} method="get" className={styles.picker} aria-label="Choose staff time date">
          <label>School date<input type="date" name="day" min={oldestStaffTimeDay(caps.schoolToday)} max={caps.schoolToday} defaultValue={allowed&&day?day:undefined} required/></label>
          <button type="submit" className="button secondary">Show my record</button>
          {!current&&<a href={root} className="button secondary">Show today</a>}
        </form>}
      <a href={root+'?view=recorded'} className="button secondary">Find recorded school dates</a>
      {!allowed&&<p role="alert" className="alert">Choose an exact date within the school’s 30-day history window.</p>}
    </section>
    {allowed&&day&&<section className="panel" aria-labelledby="time-own">
      <h2 id="time-own">My record for <time dateTime={day}>{day}</time></h2>
      {!current&&<p className="hint">Past days are read-only. No times are added automatically.</p>}
      {/* A history lookup can return 404 after the school date rolls and the selected day ages out. */}
      {!record?<p>{clockChanged?'Could not confirm a check-in for this date. This view is read-only.':
        current?'No check-in was found for this date.':
        'Could not confirm a check-in for this date. The school’s history window may have changed.'}</p>:<>
        <p>Recorded timezone: {record.timezone}.</p>
        <dl className={styles.times}>
          <div><dt>Check-in</dt><dd><time dateTime={record.checkedInAt}>{staffTimeLocalClock(record.checkedInAt,record.timezone)}</time></dd></div>
          <div><dt>Check-out</dt><dd>{record.checkedOutAt
            ? <time dateTime={record.checkedOutAt}>{staffTimeLocalClock(record.checkedOutAt,record.timezone)}</time>:'Not recorded'}</dd></div>
          {interval&&<div><dt>Between check-in and check-out</dt><dd>{interval}</dd></div>}
        </dl>
        {interval&&<p className="hint">Rounded down to whole minutes. This is not a calculation of hours worked.</p>}
        {clockChanged&&<p className="hint">This view is read-only. Check the current school date before reviewing an action.</p>}
        {current&&record.state==='OPEN'&&record.timezone!==caps.timezone&&
          <p className="hint">The school timezone changed after check-in. Check-out is unavailable for this record.</p>}
      </>}
    </section>}
    {ticket&&action&&day&&<StaffTimeReview ticket={ticket} action={action} day={day} timezone={caps.timezone}/>}
  </HomeworkFrame>;
}

async function recordedStaffTimePage(school:{id:string;displayName:string},token:string,day?:string){
  const root=staffTimePath(school.id),list=root+'?view=recorded';
  const data=await academicView(ownRecordedStaffTime(token,school.id,day)).catch((cause:unknown)=>{
    if(ownRecordedTimeUnavailable(cause))return null;
    throw cause;
  });
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school workspace" title="My staff time">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="time-recorded">
      <h2 id="time-recorded">{day?'Recorded school-day entry':'Recorded school dates'}</h2>
      {!data?<p role="alert">The recorded {day?'entry':'dates'} could not be verified.</p>:data.record?<>
        <p>Read-only entry for <time dateTime={data.record.day}>{data.record.day}</time>.</p>
        <p>Recorded timezone: {data.record.timezone}.</p>
        <dl className={styles.times}>
          <div><dt>Check-in</dt><dd><time dateTime={data.record.checkedInAt}>{staffTimeLocalClock(data.record.checkedInAt,data.record.timezone)}</time></dd></div>
          <div><dt>Check-out</dt><dd>{data.record.checkedOutAt
            ? <time dateTime={data.record.checkedOutAt}>{staffTimeLocalClock(data.record.checkedOutAt,data.record.timezone)}</time>:'Not recorded'}</dd></div>
        </dl>
      </>:<>
        <p>Only school dates with a recorded check-in are shown.</p>
        {data.days.length===0?<p>No check-in dates are recorded in this window.</p>:
          <ul>{data.days.map((date)=><li key={date}><a href={list+'&day='+encodeURIComponent(date)}><time dateTime={date}>{date}</time></a></li>)}</ul>}
      </>}
      {!data&&<p><a href={day?list+'&day='+encodeURIComponent(day):list}>Retry the same read</a></p>}
      <p><a href={day?list:root}>{day?'Back to recorded dates':'Back to staff time'}</a></p>
    </section>
  </HomeworkFrame>;
}
