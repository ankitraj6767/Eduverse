import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { memberHelpdeskAvailable, memberHelpdeskTicket } from '../../../../../lib/member-helpdesk-api';
import { helpdeskStateLabel, helpdeskUrl } from '../../../../../lib/member-helpdesk-contracts';
import { sealHelpdesk } from '../../../../../lib/member-helpdesk-ticket';
import { memberHelpdeskNotes } from '../../../../../lib/member-helpdesk-note-api';
import { helpdeskMemberCanAppend, helpdeskNoteQuery, helpdeskNoteUrl, MEMBER_HELPDESK_NOTE_PAGE } from '../../../../../lib/member-helpdesk-note-contracts';
import { openHelpdeskNote, sealHelpdeskNote } from '../../../../../lib/member-helpdesk-note-ticket';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import styles from '../helpdesk.module.css';
import { HelpdeskNoteForm } from './note-form';

export const metadata: Metadata = {
  title: 'Ticket follow-up', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';
const formatTime = new Intl.DateTimeFormat('en', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'UTC' });

export default async function HelpdeskHistory({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = helpdeskNoteQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberHelpdeskAvailable(token, school.id))) notFound();
  const { selection } = query.data;
  const selected = await openHelpdeskNote(key(), selection, token, school.id);
  if (selected?.kind !== 'history') notFound();
  const ticket = await academicView(memberHelpdeskTicket(token, school.id, selected.ticket));
  const rows = await academicView(memberHelpdeskNotes(token, school.id, ticket.id, selected.after).catch((error: unknown) => {
    if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  }));
  const detailLink = sealHelpdesk(key(), token, school.id, { kind: 'detail', ticket: ticket.id })
    .then((location) => helpdeskUrl(school.id, location));
  if (rows === null) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school portal" title="Ticket follow-up">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="note-history-unavailable">
      <h2 id="note-history-unavailable">Follow-up history unavailable</h2>
      <p id="note-history-retry-status" role="status">Follow-up history could not be checked right now.</p>
      <p><a className="button secondary" href={helpdeskNoteUrl(school.id, selection)}
        aria-describedby="note-history-retry-status">Retry this follow-up page</a></p>
      <p><a href={await detailLink}>Back to ticket details</a></p>
    </section>
  </HomeworkFrame>;
  const notes = rows.slice(0, MEMBER_HELPDESK_NOTE_PAGE);
  const link = async (after: number) =>
    helpdeskNoteUrl(school.id, await sealHelpdeskNote(key(), token, school.id, { kind: 'history', ticket: ticket.id, after }));
  const [detail, first, next] = await Promise.all([
    detailLink,
    selected.after ? link(0) : null,
    rows.length > notes.length ? link(notes.at(-1)!.sequence) : null,
  ]);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Ticket follow-up">
    <RevalidatePrivatePage />
    <div className={styles.helpdesk}>
      <p><a href={detail}>Back to ticket details</a></p>
      <p className="lead">{ticket.title} · {helpdeskStateLabel[ticket.state]}</p>
      <section className="panel" aria-labelledby="note-history">
        <h2 id="note-history">Follow-up history</h2>
        {notes.length ? <ol className="academic-list" start={notes[0].sequence}>{notes.map(({ sequence, authorKind, body, createdAt }) =>
          <li key={sequence} id={'note-' + sequence} value={sequence}>
            <div>
              <h3>{authorKind === 'MEMBER' ? 'You' : 'School support'}</h3>
              <p><time dateTime={createdAt}>{formatTime.format(new Date(createdAt))} (UTC)</time></p>
              <p className={styles.plain}>{body}</p>
            </div>
          </li>)}</ol> : <p>{selected.after ? 'No more follow-up notes on this page.' : 'There are no follow-up notes yet.'}</p>}
        {(first || next) && <nav className="pagination" aria-label="Follow-up pages">
          {first && <a href={first}>First page</a>}{next && <a href={next}>Next page</a>}
        </nav>}
      </section>
      <section className="panel" aria-labelledby="note-entry">
        <h2 id="note-entry">Ticket notes</h2>
        {helpdeskMemberCanAppend(ticket.state) ? <HelpdeskNoteForm key={selection} school={school.id} selection={selection} />
          : <p>This ticket is closed. Its history is read-only.</p>}
      </section>
    </div>
  </HomeworkFrame>;
}
