import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { calendarDay } from '../../../../../lib/calendar-event-contracts';
import { linkedChildren } from '../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { memberTransportEnabled } from '../../../../../lib/member-transport-api';
import { memberTransportUrl } from '../../../../../lib/member-transport-contracts';
import { sealTransportSelection } from '../../../../../lib/member-transport-ticket';
import { readMemberTransportTrips, readMemberTripWindow } from '../../../../../lib/member-transport-trip-api';
import { adjacentMemberTripDays, MEMBER_TRIP_LIMIT, memberTransportTripQuery, memberTransportTripUrl, withinMemberTripWindow } from '../../../../../lib/member-transport-trip-contracts';
import { openTransportTripSelection, sealTransportTripSelection } from '../../../../../lib/member-transport-trip-ticket';
import { ownStudent } from '../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import styles from './trips.module.css';

export const metadata: Metadata = { title: 'Recorded transport trips', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

const directions = { PICKUP: 'Pickup', DROP_OFF: 'Drop-off' };
const states = { STARTED: 'Recorded as started', ENDED: 'Recorded as ended', CANCELLED: 'Recorded as cancelled' };
const marks = { UNMARKED: 'No mark recorded', BOARDED: 'Boarded', ABSENT: 'Absent', DROPPED_OFF: 'Dropped off' };
function optional<T>(request: Promise<T>) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return null;
    throw cause;
  });
}

async function currentOwnTripAudience(token: string, schoolId: string) {
  try {
    const enabled = await memberTransportEnabled(token, schoolId);
    if (enabled) await ownStudent(token, schoolId);
    return enabled;
  } catch (cause) {
    // A transient final check does not turn verified rows into an empty day.
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }
}

async function currentLinkedTripAudience(token: string, schoolId: string, studentId: string, after?: string) {
  try {
    if (!await memberTransportEnabled(token, schoolId)) return false;
    const rows = await linkedChildren(token, schoolId, after, CHILD_PAGE_SIZE + 1, { requireCompleteResponse: true });
    if (new Set(rows.map(({ studentId }) => studentId)).size !== rows.length) return null;
    return rows.slice(0, CHILD_PAGE_SIZE).some((row) => row.studentId === studentId);
  } catch (cause) {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }
}

export default async function RecordedTransportTrips({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const input = memberTransportTripQuery.safeParse(await searchParams);
  if (!input.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberTransportEnabled(token, school.id))) notFound();
  const { view, selection, day } = input.data;
  const requested = selection ? await openTransportTripSelection(key(), selection, token, school.id) : null;
  if (selection && !requested) notFound();
  if (day !== undefined && view === 'children' && requested?.kind !== 'child') notFound();

  const [own, links] = await academicView(Promise.all([
    view !== 'children' ? optional(ownStudent(token, school.id)) : null,
    view !== 'self' ? optional(linkedChildren(token, school.id, requested?.after, view === 'children' ? CHILD_PAGE_SIZE + 1 : 1)) : null,
  ]));
  if ((!view && !own && !links?.length) || (view === 'self' && !own) || (view === 'children' && links === null)) notFound();
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selected = requested?.kind === 'child' ? children.find(({ studentId }) => studentId === requested.studentId) : undefined;
  if (requested?.kind === 'child' && !selected) notFound();

  const canRead = view === 'self' || Boolean(selected);
  const date = calendarDay.safeParse(day);
  // An explicit school-local date is required; never infer today from the browser or host time zone.
  const window = canRead ? await academicView(readMemberTripWindow(token, school.id)) : null;
  const inWindow = window && date.success ? withinMemberTripWindow(window, date.data) : null;
  let result = date.success && inWindow ? await academicView(readMemberTransportTrips(token, school.id, date.data, selected?.studentId)) : null;
  if (view === 'self' && result?.kind === 'records') {
    const current = await academicView(currentOwnTripAudience(token, school.id));
    if (current === false) notFound();
    if (current === null) result = { kind: 'unavailable' };
  }
  // Both native reads project the current school timezone. If they disagree,
  // the selected school-local day and its trip times do not share one basis.
  if (window && result?.kind === 'records' && result.rows.some((row) => row.timezone !== window.timezone)) {
    result = { kind: 'unavailable' };
  }
  const invalidDay = day !== undefined && (!date.success || inWindow === false || result?.kind === 'invalid-day');
  // This is a manual link to the date shown, not a moving "today" or a trip read.
  const latestDateLink = window && view && day !== window.schoolToday
    ? memberTransportTripUrl(school.id, view, selection, window.schoolToday) : null;
  const picker = view === 'children' && !selected;
  const childOptions = picker ? await Promise.all(children.map(async ({ studentId, displayName }) => ({
    displayName, href: memberTransportTripUrl(school.id, 'children', await sealTransportTripSelection(key(), token, school.id,
      { kind: 'child', studentId, after: requested?.after })),
  }))) : [];
  const last = children.at(-1);
  const next = picker && links && links.length > CHILD_PAGE_SIZE && last
    ? memberTransportTripUrl(school.id, 'children', await sealTransportTripSelection(key(), token, school.id, { kind: 'page', after: last.studentId }))
    : null;
  const root = memberTransportTripUrl(school.id);
  const chooser = memberTransportTripUrl(school.id, 'children');
  // Returning to the roster keeps its cursor, not the selected child or trip date.
  const returnToChooser = selected && requested?.after
    ? memberTransportTripUrl(school.id, 'children', await sealTransportTripSelection(key(), token, school.id,
      { kind: 'page', after: requested.after }))
    : chooser;
  const stopPath = selected
    ? memberTransportUrl(school.id, 'children', await sealTransportSelection(key(), token, school.id,
      { kind: 'child', studentId: selected.studentId, after: requested?.after }))
    : memberTransportUrl(school.id, view === 'self' ? 'self' : undefined);

  // Seal navigation first; the last child-scope check must follow the trip
  // read and precede inclusion of any selected-child material in this page.
  if (requested?.kind === 'child' && selected) {
    const current = await academicView(currentLinkedTripAudience(token, school.id, requested.studentId, requested.after));
    if (current === false) notFound();
    if (current === null) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Recorded transport trips">
      <p role="status">The linked child could not be rechecked right now. Try again from the child list.</p>
      <p><a href={chooser}>Back to linked children</a></p>
    </HomeworkFrame>;
  }

  // Adjacent dates keep this exact audience selection and are read only when clicked.
  const adjacent=view&&window&&date.success&&result?.kind==='records'
    ? adjacentMemberTripDays(window,date.data):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Recorded transport trips">
    <RevalidatePrivatePage />
    <p><a href={stopPath}>{selected ? 'Current transport stop for this child' : 'Back to my transport stop'}</a></p>
    <p className="lead">Review trips and rider marks recorded by the school. These records do not show live location, delays, or the current assigned stop.</p>
    {!view && <section className="panel" aria-labelledby="trip-owner">
      <h2 id="trip-owner">Choose whose trips to view</h2>
      <p className={styles.actions}>
        {own && <a className="button" href={memberTransportTripUrl(school.id, 'self')}>View my trips</a>}
        {!!links?.length && <a className="button secondary" href={chooser}>Choose a linked child</a>}
      </p>
    </section>}
    {picker && <section className="panel" aria-labelledby="trip-picker">
      <h2 id="trip-picker">Choose a linked child</h2>
      <p><a href={root}>Back to trip choices</a></p>
      {childOptions.length ? <ul className="academic-list">{childOptions.map(({ displayName, href }) =>
        <li key={href}><strong>{displayName}</strong><a className="button secondary" href={href} aria-label={'View trips for ' + displayName}>View trips</a></li>)}
      </ul> : <p>No linked children are available on this page.</p>}
      {(requested || next) && <nav className="pagination" aria-label="Linked child pages">
        {requested && <a className="button secondary" href={chooser}>First page</a>}
        {next && <a className="button secondary" href={next}>Next page</a>}
      </nav>}
    </section>}
    {canRead && <section className="panel" aria-labelledby="trip-date">
      <h2 id="trip-date">{selected ? 'Trips for ' + selected.displayName : 'My recorded trips'}</h2>
      <p><a href={selected ? returnToChooser : root}>{selected ? 'Choose another linked child' : 'Back to trip choices'}</a></p>
      <form className={styles.dateForm} action={root} method="get" aria-label="Choose transport service date">
        <input type="hidden" name="view" value={view} />
        {selection && <input type="hidden" name="selection" value={selection} />}
        <label htmlFor="transport-service-day">School-local service date</label>
        <input id="transport-service-day" type="date" name="day" required defaultValue={date.data}
          min={window?.earliestDay} max={window?.schoolToday} disabled={!window}
          aria-describedby="transport-window" aria-invalid={invalidDay || undefined} />
        <button className="button" type="submit" disabled={!window}>Show recorded trips</button>
      </form>
      {window ? <p className="hint" id="transport-window">Available dates: {window.earliestDay} through {window.schoolToday} ({window.timezone}).</p> :
        <p role="status" id="transport-window">The school’s date window is unavailable right now. Reload to try again.</p>}
      {latestDateLink && window && <p><a className="button secondary" href={latestDateLink}>Show records for {window.schoolToday}</a></p>}
      {invalidDay && <p className="alert" role="alert">Choose a valid school-local date within the previous 31 days, including the school’s current date.</p>}
    </section>}
    {result && result.kind !== 'invalid-day' && date.success && <section className="panel" aria-labelledby="trip-results">
      <h2 id="trip-results">Recorded trips for <time dateTime={date.data}>{date.data}</time></h2>
      {view&&adjacent&&(adjacent.previous||adjacent.next)&&<nav className="workspace-tools" aria-label="Adjacent recorded trip dates">
        {adjacent.previous&&<a className="button secondary" href={memberTransportTripUrl(school.id,view,selection,adjacent.previous)}>
          Previous school date: {adjacent.previous}
        </a>}
        {adjacent.next&&<a className="button secondary" href={memberTransportTripUrl(school.id,view,selection,adjacent.next)}>
          Next school date: {adjacent.next}
        </a>}
      </nav>}
      {result.kind === 'unavailable' ? <p role="status">Trip history is unavailable right now. Try the same date again later.</p> : result.rows.length ?
        <>
          {result.rows.length === MEMBER_TRIP_LIMIT && <p className="hint">Showing up to 100 records for this date.</p>}
          <ul className={styles.trips} role="list">{result.rows.map((trip, index) =>
            <li key={index}>
              <h3>{directions[trip.direction]} · {trip.routeLabel}</h3>
              <dl>
                <div><dt>Recorded stop</dt><dd>{trip.stopLabel}</dd></div>
                <div><dt>Scheduled time</dt><dd><time dateTime={trip.scheduledTime}>{trip.scheduledTime}</time> ({trip.timezone})</dd></div>
                <div><dt>Trip state</dt><dd>{states[trip.state]}</dd></div>
                <div><dt>Rider mark</dt><dd>{marks[trip.attendance]}</dd></div>
              </dl>
            </li>)}</ul>
        </> : <p>No recorded trips were found for this date.</p>}
    </section>}
  </HomeworkFrame>;
}
