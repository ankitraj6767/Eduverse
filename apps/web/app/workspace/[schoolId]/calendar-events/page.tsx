import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { getEventCapacityCapability } from '../../../../lib/event-capacity-api';
import { EVENT_CAPACITY_GRANTS, eventCapacityGrants, eventCapacityPath } from '../../../../lib/event-capacity-contracts';
import { ApiError } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { calendarReplacementEnabled, currentCalendarManager } from '../../../../lib/reviewed-calendar-replacement-api';
import { calendarEvents, IncompleteCalendarEventPage } from '../../../../lib/calendar-event-api';
import { CALENDAR_EVENT_PAGE, CALENDAR_MANAGE, CALENDAR_READ, calendarAudience, calendarDay, calendarEventPublicationUrl, calendarEventUrl, calendarWindowSchema, defaultCalendarWindow } from '../../../../lib/calendar-event-contracts';
import { staffCalendarMonth, staffCalendarMonthUrl } from '../../../../lib/staff-calendar-month';
import { HomeworkFrame } from '../homework/frame';
import styles from './calendar.module.css';
import { CalendarStateForm } from './state-form';

export const metadata: Metadata = { title: 'School calendar events', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';
const statuses = { DRAFT: 'Draft', PUBLISHED: 'Published', CANCELLED: 'Cancelled' };

export default async function SchoolCalendarEvents({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const canManage = school.permissions.includes(CALENDAR_MANAGE);
  if (!canManage && !school.permissions.includes(CALENDAR_READ)) notFound();
  const query = await searchParams;
  const initial = defaultCalendarWindow(Date.now());
  const monthRequested = query.month !== undefined;
  const month = staffCalendarMonth(query.month);
  const candidate = monthRequested
    ? month && query.from === undefined && query.to === undefined
      ? { from: month.from, to: month.to, after: query.after }
      : null
    : query.from === undefined && query.to === undefined && query.after === undefined ? initial : query;
  const parsed = calendarWindowSchema.safeParse(candidate);
  const view = parsed.success ? parsed.data : initial;
  const rows = parsed.success ? await academicView(calendarEvents(token, school.id, view)).catch((error: unknown) => {
    if (error instanceof IncompleteCalendarEventPage ||
        (error instanceof ApiError && [502, 503, 504].includes(error.status))) return null;
    throw error;
  }) : null;
  const hasEventCapacity = rows?.some((event) => event.state === 'PUBLISHED' && event.kind === 'EVENT') &&
    EVENT_CAPACITY_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getEventCapacityCapability(token, school.id).then((caps) =>
      Object.values(eventCapacityGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const visible = rows?.slice(0, CALENDAR_EVENT_PAGE) ?? [];
  const last = visible.at(-1);
  // The list exposes only a known-event review link, not an eligibility
  // decision; native review needs the administrator's explicit target dates.
  const mayReviewReplacement=(event:typeof visible[number])=>event.kind==='EVENT'&&event.classId!==null&&
    ((event.state==='DRAFT'&&event.revision===0)||(event.state==='CANCELLED'&&event.revision===1));
  let replacementLinks=false;
  if(canManage&&calendarReplacementEnabled()&&visible.some(mayReviewReplacement)){
    const current=await currentCalendarManager(token,school.id).catch(()=>null);
    replacementLinks=!!current&&current.slug===school.slug&&await sessionToken()===token;
  }
  const base = calendarEventUrl(school.id);
  const pageUrl = (after?: string) => month && parsed.success
    ? staffCalendarMonthUrl(base, month.month, after)
    : calendarEventUrl(school.id, { ...view, after });
  const from = calendarDay.safeParse(query.from);
  const to = calendarDay.safeParse(query.to);
  const dateError = !parsed.success && !monthRequested ? 'calendar-date-error' : undefined;
  const monthError = monthRequested && !parsed.success ? 'calendar-month-error' : undefined;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="School calendar events">
    <p className="lead">View school events and closures by school-local date. A closure affects only its academic year, audience, and listed dates. Existing records stay unchanged.</p>
    {canManage && <p><Link className="button" href={base + '/new'} prefetch={false}>Create a calendar draft</Link></p>}
    <section className={'panel ' + styles.panel} aria-labelledby="calendar-filter-heading">
      <h2 id="calendar-filter-heading">Date window</h2>
      <form className={styles.form + ' ' + styles.filters} action={base} method="get" aria-label="Filter calendar dates" aria-describedby={dateError}>
        <label>From<input type="date" name="from" aria-describedby={dateError} defaultValue={from.success ? from.data : view.from} min="1900-01-01" max="9999-12-31" required /></label>
        <label>To<input type="date" name="to" aria-describedby={dateError} defaultValue={to.success ? to.data : view.to} min="1900-01-01" max="9999-12-31" required /></label>
        <button className="button secondary" type="submit">Filter dates</button>
      </form>
      {dateError && <p id={dateError} role="alert" className="alert">Enter a valid start and end date that are no more than 366 days apart, with the start first.</p>}
    </section>
    <section className={'panel ' + styles.panel} aria-labelledby="calendar-month-heading">
      <h2 id="calendar-month-heading">Monthly agenda</h2>
      <form className={styles.form + ' ' + styles.filters} action={base} method="get" aria-label="Select calendar month" aria-describedby={monthError}>
        <label>Month<input type="month" name="month" aria-describedby={monthError} defaultValue={month?.month ?? view.from.slice(0, 7)}
          min="1900-01" max="9999-12" required /></label>
        <button className="button secondary" type="submit">Show month</button>
      </form>
      {monthError && <p id={monthError} role="alert" className="alert">Choose a valid calendar month on its own; changing month starts on its first page.</p>}
      {month && parsed.success && <>
        <p className="hint"><time dateTime={month.from}>{month.from}</time> to <time dateTime={month.to}>{month.to}</time> · School local dates</p>
        <nav className="pagination" aria-label="Adjacent calendar months">
          {month.previous && <a className="button secondary" href={staffCalendarMonthUrl(base, month.previous)}>Previous month</a>}
          {month.next && <a className="button secondary" href={staffCalendarMonthUrl(base, month.next)}>Next month</a>}
        </nav>
      </>}
    </section>
    {parsed.success && rows === null && <section className={'panel ' + styles.panel} aria-labelledby="calendar-unavailable-heading">
      <h2 id="calendar-unavailable-heading">Calendar page not verified</h2>
      <p role="alert" className="alert">Could not verify calendar records for these dates. This does not mean there are no events or closures.</p>
      <p><a className="button secondary" href={pageUrl(view.after)}>Reload this calendar page</a></p>
    </section>}
    {rows !== null && <section className={'panel ' + styles.panel} aria-labelledby="calendar-list-heading">
      <h2 id="calendar-list-heading">{month && parsed.success ? 'Calendar records for ' + month.month : 'Calendar records'}</h2>
      {visible.length ? <ul className={styles.list}>{visible.map((event) => <li className={styles.item} key={event.id}>
        <h3>{event.title}</h3>
        <p>{event.kind === 'CLOSURE' ? 'Closure' : 'Event'} · {calendarAudience(event)} · <strong>{statuses[event.state]}</strong></p>
        {event.yearLabel && <p className="hint">Academic year: {event.yearLabel}</p>}
        <p><time dateTime={event.startsOn}>{event.startsOn}</time>
          {event.startsOn !== event.endsOn && <> to <time dateTime={event.endsOn}>{event.endsOn}</time></>}</p>
        {event.kind === 'CLOSURE' && <p><strong>Closure impact:</strong>{' '}
          {event.state === 'PUBLISHED'
            ? <>This published closure can block direct attendance marking, exam creation, and exam publication for its academic year and the audience above.{' '}
              {event.startsOn === event.endsOn ? 'The listed date is included.' : 'Both listed dates are included.'}</>
            : event.state === 'DRAFT'
              ? 'This draft does not block work unless published. Other closures may still apply.'
              : 'This cancelled closure does not block work. Other closures may still apply.'}
        </p>}
        {/* The exact record check is deliberate navigation, never a prefetched point read. */}
        {event.id.length===36&&/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(event.id)&&event.id!=='00000000-0000-0000-0000-000000000000'&&
          <p><a className="button secondary" href={base+'/'+event.id+'/record'}>Check saved record for {event.title}</a></p>}
        {event.state === 'PUBLISHED' && event.kind === 'EVENT' && event.revision > 0 &&
          <p><a className="button secondary" href={calendarEventPublicationUrl(school.id, event.id, event.startsOn, event.revision, view)}>Check publication for {event.title}</a></p>}
        {hasEventCapacity && event.state === 'PUBLISHED' && event.kind === 'EVENT' &&
          <p><a className="button secondary" href={eventCapacityPath(school.id, event.id) + '?' + new URLSearchParams({
            calendarFrom: view.from, calendarTo: view.to, ...(view.after ? { calendarAfter: view.after } : {}),
          })}>Seat capacity for {event.title}</a></p>}
        {replacementLinks&&mayReviewReplacement(event)&&
          <p><Link className="button secondary" href={base+'/'+event.id+'/replace'} prefetch={false}>
            {event.state==='DRAFT'?'Review draft date replacement':'Check recorded draft replacement'}
          </Link></p>}
        {canManage && <CalendarStateForm schoolId={school.id} event={event} view={view} />}
      </li>)}</ul> : <p className="hint">No calendar records overlap these dates.</p>}
      {(view.after || (last && rows.length > CALENDAR_EVENT_PAGE)) && <nav className="pagination" aria-label="Calendar event pages">
        {view.after && <Link className="button secondary" href={pageUrl()} prefetch={false}>First page</Link>}
        {last && rows.length > CALENDAR_EVENT_PAGE && <Link className="button secondary"
          href={pageUrl(last.id)} prefetch={false}>Next page</Link>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
