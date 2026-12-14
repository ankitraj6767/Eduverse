import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { currentMemberStop, memberTransportEnabled } from '../../../../lib/member-transport-api';
import { memberTransportQuery, memberTransportUrl } from '../../../../lib/member-transport-contracts';
import { openTransportSelection, sealTransportSelection } from '../../../../lib/member-transport-ticket';
import { memberTransportTripUrl } from '../../../../lib/member-transport-trip-contracts';
import { sealTransportTripSelection } from '../../../../lib/member-transport-trip-ticket';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from './stop.module.css';

export const metadata: Metadata = { title: 'My transport stop', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

function optional<T>(request: Promise<T>) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return null;
    throw cause;
  });
}
function ClockTime({ time }: { time: string | null }) {
  return time === null ? <span>Not listed</span> : <time dateTime={time}>{time}</time>;
}
export default async function MyTransportStop({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const raw = memberTransportQuery.safeParse(await searchParams);
  if (!raw.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberTransportEnabled(token, school.id))) notFound();
  const { view, selection } = raw.data;
  const requested = selection ? await openTransportSelection(key(), selection, token, school.id) : null;
  if (selection && !requested) notFound();

  const exactChild = requested?.kind === 'child' ? requested : null;
  const readExactChildPage = async () => {
    const rows = await academicView(optional(linkedChildren(token, school.id, exactChild?.after, CHILD_PAGE_SIZE + 1,
      { requireCompleteResponse: true }))).catch((cause: unknown) => {
      if ((cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
          (cause instanceof DOMException && cause.name === 'TimeoutError') ||
          cause instanceof SyntaxError || cause instanceof ZodError) return undefined;
      throw cause;
    });
    if (rows && new Set(rows.map(({ studentId }) => studentId)).size !== rows.length) return undefined;
    return rows;
  };
  const [own, links] = await academicView(Promise.all([
    view !== 'children' ? optional(ownStudent(token, school.id)) : null,
    exactChild ? readExactChildPage() :
      view !== 'self' ? optional(linkedChildren(token, school.id, requested?.after, view === 'children' ? CHILD_PAGE_SIZE + 1 : 1)) : null,
  ]));
  if ((!view && !own && !links?.length) || (view === 'self' && !own) || (view === 'children' && links === null)) notFound();
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selected = requested?.kind === 'child' ? children.find(({ studentId }) => studentId === requested.studentId) : undefined;
  if (exactChild && links !== undefined && !selected) notFound();
  const canRead = view === 'self' || Boolean(selected);
  let assignment = exactChild && links === undefined ? undefined :
    canRead ? await academicView(currentMemberStop(token, school.id, selected?.studentId)).catch((error: unknown) => {
      if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return undefined;
      throw error;
    }) : null;
  // The native 404 does not distinguish an absent stop from a lost guardian link.
  // Only in that branch, reprove the same current child before showing absence or onward history.
  if (assignment === null && exactChild) {
    const current = await readExactChildPage();
    if (current === undefined) assignment = undefined;
    else if (!current?.slice(0, CHILD_PAGE_SIZE).some(({ studentId }) => studentId === exactChild.studentId)) notFound();
  }
  const picker = view === 'children' && !exactChild;
  const childOptions = picker ? await Promise.all(children.map(async ({ studentId, displayName }) => ({
    displayName, href: memberTransportUrl(school.id, 'children', await sealTransportSelection(key(), token, school.id,
      { kind: 'child', studentId, after: requested?.after })),
  }))) : [];
  const lastChild = children.at(-1);
  const next = picker && links && links.length > CHILD_PAGE_SIZE && lastChild
    ? memberTransportUrl(school.id, 'children', await sealTransportSelection(key(), token, school.id, { kind: 'page', after: lastChild.studentId })) : null;
  const root = memberTransportUrl(school.id);
  const chooser = memberTransportUrl(school.id, 'children');
  // Returning to the roster keeps its cursor, not the selected child or trip date.
  const returnToChooser = selected && requested?.after
    ? memberTransportUrl(school.id, 'children', await sealTransportSelection(key(), token, school.id,
      { kind: 'page', after: requested.after }))
    : chooser;
  // Re-select only the child confirmed in this request, using the history audience.
  const tripsPath = assignment === undefined ? null : selected
    ? memberTransportTripUrl(school.id, 'children', await sealTransportTripSelection(key(), token, school.id,
      { kind: 'child', studentId: selected.studentId, after: requested?.after }))
    : memberTransportTripUrl(school.id, view === 'self' ? 'self' : undefined);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="My transport stop">
    <RevalidatePrivatePage />
    {tripsPath && <p><a className="button secondary" href={tripsPath}>Recorded transport trips</a></p>}
    <p className="lead">See the school’s scheduled pickup and drop-off for one assigned stop. This page does not show vehicle location or delays.</p>
    {!view && <section className="panel" aria-labelledby="transport-owner">
      <h2 id="transport-owner">Choose whose stop to view</h2>
      <p className={styles.actions}>
        {own && <a className="button" href={memberTransportUrl(school.id, 'self')}>View my stop</a>}
        {!!links?.length && <a className="button secondary" href={chooser}>Choose a linked child</a>}
      </p>
    </section>}
    {picker && <section className="panel" aria-labelledby="transport-picker">
      <h2 id="transport-picker">Choose a linked child</h2>
      <p><a href={root}>Back to transport choices</a></p>
      {childOptions.length ? <ul className="academic-list">{childOptions.map(({ displayName, href }) =>
        <li key={href}><strong>{displayName}</strong><a className="button secondary" href={href} aria-label={'View stop for ' + displayName}>View stop</a></li>)}
      </ul> : <p>No linked children are available on this page.</p>}
      {(requested || next) && <nav className="pagination" aria-label="Linked child pages">
        {requested && <a className="button secondary" href={chooser}>First page</a>}
        {next && <a className="button secondary" href={next}>Next page</a>}
      </nav>}
    </section>}
    {assignment === undefined && <section className="panel" aria-labelledby="transport-stop-unavailable">
      <h2 id="transport-stop-unavailable">Current transport stop unavailable</h2>
      <p id="transport-stop-unavailable-detail" role="alert">We couldn’t check the current stop. Reload to verify this selection.</p>
      <a className="button secondary" aria-describedby="transport-stop-unavailable-detail"
        href={memberTransportUrl(school.id, view, selection)}>Reload this transport stop</a>
    </section>}
    {canRead && assignment !== undefined && <section className="panel" aria-labelledby="transport-assignment">
      <h2 id="transport-assignment">{assignment && selected ? 'Assigned stop for ' + selected.displayName : 'Assigned stop'}</h2>
      <p><a href={selected ? returnToChooser : root}>{selected ? 'Choose another linked child' : 'Back to transport choices'}</a></p>
      {assignment ? <>
        <dl className={styles.stop}>
          <div><dt>Route</dt><dd>{assignment.routeLabel}</dd></div>
          <div><dt>Stop</dt><dd>{assignment.stopLabel}</dd></div>
          <div><dt>Scheduled pickup</dt><dd><ClockTime time={assignment.pickup} /></dd></div>
          <div><dt>Scheduled drop-off</dt><dd><ClockTime time={assignment.dropOff} /></dd></div>
        </dl>
        <p className="hint">School local time: {assignment.timezone}. Contact the school to confirm any changes.</p>
      </> : <p>No current transport stop is available for this selection. Contact the school if you expect an assignment.</p>}
    </section>}
  </HomeworkFrame>;
}
