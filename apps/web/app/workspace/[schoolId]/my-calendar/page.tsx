import type { Metadata } from 'next';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { IncompleteMyCalendarPage, readPersonalCalendarPage } from '../../../../lib/my-calendar-api';
import { canCheckOwnSchoolClosure, schoolClosureUrl, sealOwnSchoolClosure } from '../../../../lib/member-school-closure';
import { calendarDay } from '../../../../lib/calendar-event-contracts';
import { linkedClosureOrigin, linkedClosureUrl } from '../../../../lib/linked-school-closure';
import { adjacentCalendarWindow, chooseCalendarRange, MY_CALENDAR_PAGE, personalCalendarUrl } from '../../../../lib/my-calendar-contracts';
import { key } from '../../../../lib/auth';
import { getMemberEventCaps } from '../../../../lib/member-event-registration-api';
import { mayOfferEventRegistration, memberEventUrl } from '../../../../lib/member-event-registration-contracts';
import { sealMemberEvent } from '../../../../lib/member-event-registration-ticket';
import { HomeworkFrame } from '../homework/frame';
import styles from './calendar.module.css';

export const metadata: Metadata = { title: 'My school calendar', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';
export default async function MyCalendarPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const query = await searchParams;
  const selection = chooseCalendarRange(query);
  // Keep individually valid date inputs for correction without accepting the range.
  const from = calendarDay.safeParse(query.from);
  const to = calendarDay.safeParse(query.to);
  const range = selection.kind === 'valid' ? selection.range : null;
  const received = range ? await academicView(readPersonalCalendarPage(token, school.id, range)
    .then(page => ({ kind: 'received' as const, ...page }))
    .catch((error: unknown) => {
      if (error instanceof ApiError && error.status === 403) return { kind: 'unavailable' as const };
      if (error instanceof IncompleteMyCalendarPage ||
          (error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return { kind: 'unverified' as const };
      throw error;
    })) : { kind: 'received' as const, rows: [], explicitSchoolWideRows: new Set<string>() };
  const incomplete = received.kind === 'unverified';
  const result = received.kind === 'received' ? received.rows : null;
  const rows = result?.slice(0, MY_CALENDAR_PAGE) ?? [];
  const registrationCaps = range && rows.some(({kind}) => kind === 'EVENT')
    ? await getMemberEventCaps(token, school.id).catch(() => null) : null;
  const registrationEntries = new Map(range && registrationCaps ? await Promise.all(rows
    .filter((row) => mayOfferEventRegistration(row, registrationCaps))
    .map(async(row) => [row.id, memberEventUrl(school.id, await sealMemberEvent(key(), token, school.id,
      {kind:'event',event:row.id,range}))] as const)) : []);
  const schoolWideRows = received.kind === 'received' ? received.explicitSchoolWideRows : null;
  const closureRows = rows.filter((row) => row.kind === 'CLOSURE' && schoolWideRows?.has(row.id));
  const linkedClosureLinks = new Map(range ? await Promise.all(rows.flatMap((row) => {
    const origin = linkedClosureOrigin(row, schoolWideRows?.has(row.id) === true, range);
    return origin ? [linkedClosureUrl(key(), token, school.id, { kind: 'children', origin })
      .then((href) => [row.id, href] as const)] : [];
  })) : []);
  const ownClosureLinks = new Map(range && closureRows.length && await canCheckOwnSchoolClosure(token, school.id)
    ? await Promise.all(closureRows.map(async (row) => [row.id, schoolClosureUrl(school.id,
        await sealOwnSchoolClosure(key(), token, school.id, {
          closure: row.id, startsOn: row.startsOn, endsOn: row.endsOn, range,
        }))] as const))
    : []);
  const last = rows.at(-1);
  const root = personalCalendarUrl(school.id);
  const unpaged = range ? { from: range.from, to: range.to } : null;
  const previousDates = range && result !== null ? adjacentCalendarWindow(range, -1) : null;
  const nextDates = range && result !== null ? adjacentCalendarWindow(range, 1) : null;
  const older = range?.after && unpaged ? personalCalendarUrl(school.id, unpaged) : null;
  const newer = last && result && result.length > MY_CALENDAR_PAGE && unpaged ?
    personalCalendarUrl(school.id, { ...unpaged, after: last.id }) : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption={school.displayName} title="My school calendar">
    <p className="lead">See published school-wide dates and only the class dates you’re authorized to see. Dates use the school’s local calendar.</p>
    <section className={'panel ' + styles.panel} aria-labelledby="calendar-range">
      <h2 id="calendar-range">Choose a date range</h2>
      <form method="get" className={styles.form} action={root} aria-label="Choose school calendar dates">
        <label>From date<input name="from" type="date" min="1900-01-01" max="9999-12-31" defaultValue={from.success ? from.data : undefined} required /></label>
        <label>To date<input name="to" type="date" min="1900-01-01" max="9999-12-31" defaultValue={to.success ? to.data : undefined} required /></label>
        <button type="submit" className="button">Show calendar dates</button>
      </form>
      <p className="hint">Both dates are inclusive. Choose an end date no more than 366 days after the start.</p>
      {selection.kind === 'invalid' && <p className="alert" role="alert">Choose two valid dates in order, no more than 366 days apart.</p>}
    </section>
    {range && <section className={'panel ' + styles.panel + ' ' + styles.results} aria-labelledby="calendar-events">
      <h2 id="calendar-events">Published calendar dates</h2>
      <p className="hint"><time dateTime={range.from}>{range.from}</time> to <time dateTime={range.to}>{range.to}</time> · School local dates</p>
      {(previousDates || nextDates) && <nav className="pagination" aria-label="Adjacent calendar date ranges">
        {previousDates && <a className="button secondary" href={personalCalendarUrl(school.id, previousDates)}>Previous date range</a>}
        {nextDates && <a className="button secondary" href={personalCalendarUrl(school.id, nextDates)}>Next date range</a>}
      </nav>}
      {incomplete ? <>
        <p role="status">Published calendar dates could not be verified for this page.</p>
        <p><a className="button secondary" href={personalCalendarUrl(school.id, range)}>Retry this calendar page</a></p>
      </> : result === null ? <p role="status">The school calendar is not available for this workspace.</p> : rows.length ?
        <ul className={styles.eventList}>{[...rows].sort((a, b) => a.startsOn.localeCompare(b.startsOn) || a.title.localeCompare(b.title)).map((row) =>
          <li key={row.id} className={styles.event + (row.kind === 'CLOSURE' ? ' ' + styles.closure : '')}>
            <p className="eyebrow">{row.kind === 'CLOSURE' ? 'Attendance closure' : 'Event'}</p>
            <h3>{row.title}</h3>
            <p><time dateTime={row.startsOn}>{row.startsOn}</time>{row.endsOn !== row.startsOn &&
              <> through <time dateTime={row.endsOn}>{row.endsOn}</time></>}</p>
            <p className="hint">{row.classLabel ? row.classLabel + ' · Section ' + row.section :
              schoolWideRows?.has(row.id) ? 'School-wide' : 'Audience could not be verified'}</p>
            {registrationEntries.has(row.id) && <a className="button secondary" href={registrationEntries.get(row.id)}
              aria-label={'View registration for ' + row.title}>View registration</a>}
            {row.kind === 'CLOSURE' && (row.classLabel !== null || schoolWideRows?.has(row.id)) &&
              <p className="hint">Attendance marking is closed for these dates in the indicated scope.</p>}
            {linkedClosureLinks.has(row.id) && <a className="button secondary" href={linkedClosureLinks.get(row.id)}
              referrerPolicy="no-referrer">Check closure for a linked child</a>}
            {ownClosureLinks.has(row.id) && <a className="button secondary" href={ownClosureLinks.get(row.id)}>
              Verify published closure
            </a>}
          </li>)}</ul> : <p>No published calendar dates are available on this page.</p>}
      {result !== null && (older || newer) && <nav className="pagination" aria-label="Calendar pages">
        {older && <a className="button secondary" href={older}>First page</a>}
        {newer && <a className="button secondary" href={newer}>Next page</a>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
