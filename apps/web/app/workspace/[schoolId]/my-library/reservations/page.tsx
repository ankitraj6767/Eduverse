import { randomUUID } from 'node:crypto';
import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { linkedChildren } from '../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { memberLibraryCatalog } from '../../../../../lib/member-library-api';
import { MEMBER_LIBRARY_PAGE, memberLibraryUrl } from '../../../../../lib/member-library-contracts';
import { getMemberLibraryReservationCapability, getMemberLibraryReservations, UnverifiedMemberReservationHistory }
  from '../../../../../lib/member-library-reservation-api';
import { LIBRARY_RESERVATION_PAGE, canCancelLibraryReservation, libraryReservationQuery, libraryReservationStateText,
  libraryReservationUrl, type LibraryReservationChoice, type LibraryReservationRow } from '../../../../../lib/member-library-reservation-contracts';
import { openLibraryReservation, sealLibraryReservation } from '../../../../../lib/member-library-reservation-ticket';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import { LibraryReservationConfirmation } from './confirmation';
import styles from './reservations.module.css';

export const metadata: Metadata = {
  title:'Library reservations', robots:{ index:false, follow:false }, referrer:'no-referrer',
  formatDetection:{ telephone:false, address:false, email:false },
};
export const dynamic = 'force-dynamic';
function ReservationFields({ row }: { row: LibraryReservationRow }) {
  return <dl>
    <dt>Status</dt><dd>{libraryReservationStateText[row.state]}</dd>
    {(row.state === 'WAITING' || row.state === 'READY') && <>
      <dt>Current queue position</dt><dd>{row.position ?? 'Not currently eligible in the queue'}</dd>
    </>}
    <dt>Expiry (start of school-local date)</dt><dd><time dateTime={row.expiresOn}>{row.expiresOn}</time></dd>
  </dl>;
}
export default async function MemberReservations({ params, searchParams }: {
  params: Promise<{ schoolId:string }>; searchParams: Promise<Record<string,string|string[]|undefined>>;
}) {
  const input = libraryReservationQuery.safeParse(await searchParams);
  if (!input.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const cap = await academicView(getMemberLibraryReservationCapability(token, school.id));
  if (!cap.enabled && !cap.canReadLinkedChildren) notFound();
  const { selection } = input.data;
  const view = selection ? await openLibraryReservation(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'review-reserve' || view.kind === 'review-cancel')) notFound();
  if ((view?.kind === 'self' || view?.kind === 'reserve' || view?.kind === 'cancel') && !cap.enabled) notFound();
  if (view?.kind === 'child') {
    if (!cap.canReadLinkedChildren) notFound();
    const current = await academicView(linkedChildren(token, school.id, view.childAfter, CHILD_PAGE_SIZE + 1));
    if (!current.slice(0, CHILD_PAGE_SIZE).some(({ studentId }) => studentId === view.child)) notFound();
  }
  const root = libraryReservationUrl(school.id);
  const childrenPath = '/workspace/' + school.id + '/my-children';
  const sign = (choice: LibraryReservationChoice) => sealLibraryReservation(key(), token, school.id, choice);
  const link = async (choice: LibraryReservationChoice) => libraryReservationUrl(school.id, await sign(choice));
  const self = cap.enabled ? await link({ kind:'self' }) : null;
  const catalogue = view?.kind === 'reserve' ? { search:view.search, after:view.after } : undefined;
  const book = view?.kind === 'reserve' && catalogue ? (await academicView(memberLibraryCatalog(token, school.id, catalogue)))
    .slice(0, MEMBER_LIBRARY_PAGE).find(({ cursor }) => cursor === view.book) : null;
  if (view?.kind === 'reserve' && !book) notFound();
  // A still-published title can lose its last active copy after the user opens the catalogue.
  const canReviewReservation = book && book.activeCopies > 0;

  const historyTarget = view?.kind === 'self' || view?.kind === 'child' || view?.kind === 'cancel' ? view : null;
  const history = historyTarget ? await academicView(getMemberLibraryReservations(token, school.id, historyTarget.after,
    historyTarget.kind === 'child' ? historyTarget.child : undefined)).catch((cause:unknown) => {
      if (cause instanceof UnverifiedMemberReservationHistory ||
          (cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status)) ||
          (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
      throw cause;
    }) : [];
  const rows = history?.slice(0, LIBRARY_RESERVATION_PAGE) ?? [];
  const unverified = history === null ? <>
    <p role="status">This reservation history page could not be verified. No reservation status is shown.</p>
    <a className="button secondary" referrerPolicy="no-referrer" href={libraryReservationUrl(school.id, selection)}>
      Retry this reservation page
    </a>
  </> : null;
  const requestedCancel = view?.kind === 'cancel' ? rows.find((item) => item.id === view.reservation &&
    item.bookId === view.book && item.revision === view.revision && canCancelLibraryReservation(item)) : null;
  const canPage = view?.kind === 'self' || view?.kind === 'child';
  const [first, next, reserve, cancel, back] = await Promise.all([
    history !== null && canPage && view.after ? link({ ...view, after:undefined }) : null,
    history !== null && canPage && history.length > rows.length ? link({ ...view, after:rows.at(-1)!.id }) : null,
    canReviewReservation ? sign({ kind:'review-reserve', book:book.cursor, operation:randomUUID() }) : null,
    requestedCancel && view?.kind === 'cancel' ? sign({ kind:'review-cancel', book:requestedCancel.bookId,
      reservation:requestedCancel.id, revision:0, after:view.after }) : null,
    view?.kind === 'cancel' ? link({ kind:'self', after:view.after }) : null,
  ]);
  const rowLinks = view?.kind === 'self' ? await Promise.all(rows.map((item) => canCancelLibraryReservation(item)
    ? link({ kind:'cancel', book:item.bookId, reservation:item.id, revision:0, after:view.after }) : null)) : [];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Library reservations">
    <RevalidatePrivatePage />
    <div className={styles.reservations}>
      <p className={styles.actions}><a href={memberLibraryUrl(school.id, catalogue)}>Back to library catalogue</a>
        {view && <a href={root}>Reservation options</a>}</p>
      <p className="lead">Queue status reflects eligible reservations in request order and available copies now. Ready is not an assignment to a specific copy.</p>
      {!view && <section className="panel" aria-labelledby="library-reservation-options"><h2 id="library-reservation-options">Choose what to view</h2>
        <p className={styles.actions}>
          {self && <a className="button secondary" href={self}>View my reservations</a>}
          {cap.canReadLinkedChildren && <a className="button secondary" href={childrenPath}>Choose a linked child</a>}
        </p>
      </section>}
      {book && <section className="panel" aria-labelledby="library-reserve-exact">
        <h2 id="library-reserve-exact">{reserve ? 'Review exact reservation' : 'This title cannot be reserved right now'}</h2>
        <h3>{book.title}</h3>{book.isbn && <p>ISBN: {book.isbn}</p>}
        {reserve ? <>
          <p>This requests one place in the queue for this edition. The library will show the current status and school-local expiry after it is recorded.</p>
          <LibraryReservationConfirmation key={reserve} school={school.id} selection={reserve} cancel={false} />
        </> : <p role="status">There are no active copies of this title. Return to the catalogue to browse published books.</p>}
      </section>}
      {canPage && <section className="panel" aria-labelledby="library-reservation-history">
        <h2 id="library-reservation-history">{view.kind === 'self' ? 'My reservation history' : 'Linked child reservation history'}</h2>
        {view.kind === 'child' && <p>Read-only. <a href={view.childAfter
          ? childrenPath + '?' + new URLSearchParams({ after: view.childAfter }) : childrenPath}>Choose another linked child</a>.</p>}
        {unverified ?? (rows.length ? <ul className={styles.rows} role="list">{rows.map((row, index) => <li className={styles.row} key={row.id}>
          <h3>{row.title}</h3><ReservationFields row={row} />
          {rowLinks[index] && <a className="button secondary" href={rowLinks[index]!}>Review cancellation</a>}
        </li>)}</ul> : <p>No reservations are recorded on this page.</p>)}
        {(first || next) && <nav className="pagination" aria-label="Reservation pages">
          {first && <a href={first}>First page</a>}{next && <a href={next}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind === 'cancel' && <section className="panel" aria-labelledby="library-cancel-exact"><h2 id="library-cancel-exact">Review exact cancellation</h2>
        {back && <p><a href={back}>Back to current reservations</a></p>}
        {unverified ?? (requestedCancel && cancel ? <><h3>{requestedCancel.title}</h3><ReservationFields row={requestedCancel} />
          <p>This removes the reservation from your queue. It does not return a loan.</p>
          <LibraryReservationConfirmation key={cancel} school={school.id} selection={cancel} cancel />
        </> : <p>This reservation can no longer be cancelled. Check its latest status in your history.</p>)}
      </section>}
    </div>
  </HomeworkFrame>;
}
