import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { helpdeskNoteUrl } from '../../../../lib/member-helpdesk-note-contracts';
import { sealHelpdeskNote } from '../../../../lib/member-helpdesk-note-ticket';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { memberHelpdeskAvailable, memberHelpdeskCategories, memberHelpdeskTicket, memberHelpdeskTickets } from '../../../../lib/member-helpdesk-api';
import { canReviewHelpdeskCancellation, helpdeskQuery, helpdeskStateLabel, helpdeskUrl, MEMBER_HELPDESK_PAGE, type HelpdeskSelection, type HelpdeskTicket } from '../../../../lib/member-helpdesk-contracts';
import { openHelpdesk, sealHelpdesk } from '../../../../lib/member-helpdesk-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { HelpdeskCancellationForm, HelpdeskDraftForm } from './forms';
import styles from './helpdesk.module.css';

export const metadata: Metadata = {
  title: 'My helpdesk', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';
const displayTime = (instant: string) =>
  new Intl.DateTimeFormat('en', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'UTC' }).format(new Date(instant)) + ' (UTC)';
function TicketText({ ticket }: { ticket: HelpdeskTicket }) {
  return <dl>
    <dt>Category</dt><dd>{ticket.categoryLabel}</dd>
    <dt>Subject</dt><dd>{ticket.title}</dd>
    <dt>State</dt><dd>{helpdeskStateLabel[ticket.state]}</dd>
    <dt>Opened</dt><dd><time dateTime={ticket.createdAt}>{displayTime(ticket.createdAt)}</time></dd>
    {ticket.closedAt && <><dt>Closed</dt><dd><time dateTime={ticket.closedAt}>{displayTime(ticket.closedAt)}</time></dd></>}
    <dt>Description</dt><dd className={styles.plain}>{ticket.body}</dd>
    {ticket.resolution && <><dt>School response</dt><dd className={styles.plain}>{ticket.resolution}</dd></>}
  </dl>;
}

export default async function MyHelpdesk({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = helpdeskQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberHelpdeskAvailable(token, school.id))) notFound();
  const { selection } = query.data;
  const view = selection ? await openHelpdesk(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'open-review' || view.kind === 'cancel-review')) notFound();
  const sign = (choice: HelpdeskSelection) => sealHelpdesk(key(), token, school.id, choice);
  const link = async (choice: HelpdeskSelection) => helpdeskUrl(school.id, await sign(choice));
  const root = helpdeskUrl(school.id);
  const [categoriesUrl, ticketsUrl] = await Promise.all([link({ kind: 'categories' }), link({ kind: 'tickets' })]);
  const categories = view?.kind === 'categories' || view?.kind === 'category'
    ? await academicView(memberHelpdeskCategories(token, school.id, view.after)) : [];
  const tickets = view?.kind === 'tickets' ? await academicView(memberHelpdeskTickets(token, school.id, view.after)) : [];
  const item = view?.kind === 'detail' || view?.kind === 'cancel'
    ? await academicView(memberHelpdeskTicket(token, school.id, view.ticket)) : null;
  const pageCategories = categories.slice(0, MEMBER_HELPDESK_PAGE);
  const pageTickets = tickets.slice(0, MEMBER_HELPDESK_PAGE);
  const chosenCategory = view?.kind === 'category' ? pageCategories.find(({ id }) => id === view.category) : null;
  if (view?.kind === 'category' && !chosenCategory) {
    const back = view.after ? await link({ kind: 'categories', after: view.after }) : categoriesUrl;
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="My helpdesk">
      <RevalidatePrivatePage />
      <section className="panel" aria-labelledby="support-category-unavailable">
        <h2 id="support-category-unavailable">Selected support category unavailable</h2>
        <p>No ticket draft was opened. Return to the support categories to choose an available one.</p>
        <a className="button secondary" href={back}>Back to support categories</a>
      </section>
    </HomeworkFrame>;
  }
  const categoryLinks = view?.kind === 'categories' ? await Promise.all(pageCategories.map(async ({ id, label }) => ({
    label, url: await link({ kind: 'category', category: id, after: view.after }),
  }))) : [];
  const ticketLinks = view?.kind === 'tickets' ? await Promise.all(pageTickets.map(async ({ id, title, categoryLabel, state }) => ({
    title, categoryLabel, state, url: await link({ kind: 'detail', ticket: id }),
  }))) : [];
  const nextCategory = view?.kind === 'categories' && categories.length > MEMBER_HELPDESK_PAGE
    ? await link({ kind: 'categories', after: pageCategories.at(-1)!.id }) : null;
  const nextTicket = view?.kind === 'tickets' && tickets.length > MEMBER_HELPDESK_PAGE
    ? await link({ kind: 'tickets', after: pageTickets.at(-1)!.id }) : null;
  const historyUrl = view?.kind === 'detail' && item
    ? helpdeskNoteUrl(school.id, await sealHelpdeskNote(key(), token, school.id, { kind: 'history', ticket: item.id }))
    : null;
  const cancelUrl = view?.kind === 'detail' && item && canReviewHelpdeskCancellation(item)
    ? await link({ kind: 'cancel', ticket: item.id }) : null;
  const review = view?.kind === 'cancel' && item && canReviewHelpdeskCancellation(item)
    ? await sign({ kind: 'cancel-review', ticket: item.id, revision: item.revision, state: item.state }) : null;
  const detailUrl = view?.kind === 'cancel' && item ? await link({ kind: 'detail', ticket: item.id }) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="My helpdesk">
    <RevalidatePrivatePage />
    <div className={styles.helpdesk}>
      <p className="lead">Open a school support ticket or check tickets you opened. This is an in-app helpdesk, not an emergency contact.</p>
      <nav aria-label="Helpdesk options" className={styles.actions}>
        {view && <a href={root}>Helpdesk home</a>}
        <a className="button secondary" href={categoriesUrl}>Open a ticket</a>
        <a className="button secondary" href={ticketsUrl}>View my tickets</a>
      </nav>
      {view?.kind === 'categories' && <section className="panel" aria-labelledby="helpdesk-categories">
        <h2 id="helpdesk-categories">Choose a support category</h2>
        {categoryLinks.length ? <ul className="academic-list">{categoryLinks.map(({ label, url }) =>
          <li key={url}><a href={url}>{label}</a></li>)}</ul> : <p>No support categories are available on this page.</p>}
        {(view.after || nextCategory) && <nav aria-label="Category pages" className="pagination">
          {view.after && <a href={categoriesUrl}>First page</a>}
          {nextCategory && <a href={nextCategory}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind === 'category' && selection && chosenCategory && <section className="panel" aria-labelledby="helpdesk-compose">
        <h2 id="helpdesk-compose">Draft a support ticket</h2>
        <HelpdeskDraftForm key={selection} school={school.id} selection={selection} category={chosenCategory.label} />
      </section>}
      {view?.kind === 'tickets' && <section className="panel" aria-labelledby="helpdesk-tickets">
        <h2 id="helpdesk-tickets">Tickets I opened</h2>
        {ticketLinks.length ? <ul className="academic-list">{ticketLinks.map(({ title, categoryLabel, state, url }) =>
          <li key={url}><div><a href={url}>{title}</a><p>{categoryLabel} · {helpdeskStateLabel[state]}</p></div></li>)}</ul>
          : <p>No tickets are available on this page.</p>}
        {(view.after || nextTicket) && <nav aria-label="Ticket pages" className="pagination">
          {view.after && <a href={ticketsUrl}>First page</a>}
          {nextTicket && <a href={nextTicket}>Next page</a>}
        </nav>}
      </section>}
      {item && <section className="panel" aria-labelledby="helpdesk-exact">
        <h2 id="helpdesk-exact">{view?.kind === 'cancel' ? 'Review ticket cancellation' : 'Ticket details'}</h2>
        <TicketText ticket={item} />
        {historyUrl && <p><a className="button secondary" href={historyUrl}>View follow-up history</a></p>}
        {cancelUrl && <a className="button secondary" href={cancelUrl}>Review cancellation</a>}
        {detailUrl && <p><a href={detailUrl}>Back to current ticket</a></p>}
        {view?.kind === 'cancel' && (review ? <HelpdeskCancellationForm school={school.id} selection={review} />
          : <p>This ticket can no longer be cancelled.</p>)}
      </section>}
    </div>
  </HomeworkFrame>;
}
