import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { memberConferencesEnabled, memberConferenceChildren, memberConferenceList } from '../../../../lib/member-conference-api';
import {
  MEMBER_CONFERENCE_PAGE, memberConferenceQuery, memberConferenceUrl, showConferenceTime,
  type MemberConferenceSelection, type MemberConferenceItem,
} from '../../../../lib/member-conference-contracts';
import { openMemberConference, sealMemberConference } from '../../../../lib/member-conference-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { ConferenceReviewForm } from './review-form';
import styles from './conferences.module.css';

export const metadata: Metadata = {
  title: 'Parent–teacher conferences', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

function Details({ item }: { item: MemberConferenceItem }) {
  return <dl className={styles.details}>
    <div><dt>Facilitator</dt><dd>{item.facilitatorLabel}</dd></div>
    <div><dt>Starts</dt><dd><time dateTime={item.startsAt}>{showConferenceTime(item.startsAt, item.timezone)}</time></dd></div>
    <div><dt>Ends</dt><dd><time dateTime={item.endsAt}>{showConferenceTime(item.endsAt, item.timezone)}</time></dd></div>
    <div><dt>School time zone</dt><dd>{item.timezone}</dd></div>
  </dl>;
}
export default async function MemberConferences({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const raw = memberConferenceQuery.safeParse(await searchParams);
  if (!raw.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberConferencesEnabled(token, school.id))) notFound();
  const selection = raw.data.selection;
  const opened = selection ? await openMemberConference(key(), selection, token, school.id) : null;
  if (selection && !opened) notFound();
  const cursor = opened?.kind === 'children' ? opened.after : opened?.childAfter;
  const roster = await academicView(memberConferenceChildren(token, school.id, cursor));
  const children = roster.slice(0, CHILD_PAGE_SIZE);
  if (!opened && !children.length) notFound();
  const child = opened?.kind === 'child' || opened?.kind === 'review'
    ? children.find(({ studentId }) => studentId === opened.child) : undefined;
  if (opened && opened.kind !== 'children' && !child) notFound();
  const root = memberConferenceUrl(school.id);
  const seal = async (target: MemberConferenceSelection) => memberConferenceUrl(school.id, await sealMemberConference(key(), token, school.id, target));
  const childOptions = !child ? await Promise.all(children.map(async ({ studentId, displayName }) => ({
    displayName, href: await seal({ kind: 'child', child: studentId, childAfter: cursor }),
  }))) : [];
  const finalChild = children.at(-1);
  const moreChildren = !child && roster.length > CHILD_PAGE_SIZE && finalChild
    ? await seal({ kind: 'children', after: finalChild.studentId }) : null;
  const childScope = child ? { kind: 'child' as const, child: child.studentId, childAfter: cursor } : null;
  // Review breadcrumbs carry only the current browse pages; confirmation still uses the exact review item.
  const childHome = childScope && opened?.kind === 'review'
    ? await seal({ ...childScope, slotsAfter: opened.slotsAfter, ownAfter: opened.ownAfter }) : root;
  const slotsAfter = opened?.kind === 'child' ? opened.slotsAfter : undefined;
  const ownAfter = opened?.kind === 'child' ? opened.ownAfter : undefined;
  const showingList = opened?.kind === 'child' && childScope;
  const [slots, bookings] = showingList ? await academicView(Promise.all([
    memberConferenceList(token, school.id, showingList.child, 'slots', slotsAfter),
    memberConferenceList(token, school.id, showingList.child, 'reservations', ownAfter),
  ])) : [[], []];
  const lists = showingList ? await Promise.all([
    { operation: 'book' as const, label: 'Available times', items: slots, after: slotsAfter },
    { operation: 'cancel' as const, label: 'My reservations', items: bookings, after: ownAfter },
  ].map(async ({ items, operation, label, after }) => {
    const visible = items.slice(0, MEMBER_CONFERENCE_PAGE);
    const last = visible.at(-1);
    const pageScope = (after?: string) => operation === 'book'
      ? { ...showingList, slotsAfter: after, ownAfter }
      : { ...showingList, slotsAfter, ownAfter: after };
    const first = after ? await seal(pageScope()) : null;
    const next = last && items.length > visible.length ? await seal(pageScope(last.id)) : null;
    const rows = await Promise.all(visible.map(async (item) => ({
      item, href: operation === 'book' || ('canCancel' in item && item.canCancel === true)
        ? await seal({ ...showingList, kind: 'review', slotsAfter, ownAfter, operation, item }) : null,
    })));
    return { operation, label, rows, first, next };
  })) : [];

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Parent–teacher conferences">
    <RevalidatePrivatePage />
    <p className="lead">Review times and reservations for one linked child. This portal does not send notifications or provide meeting links.</p>
    {!child && <section className="panel" aria-labelledby="conference-choice">
      <h2 id="conference-choice">Choose a linked child</h2>
      {childOptions.length ? <ul className="academic-list">{childOptions.map(({ displayName, href }) => <li key={href}>
        <strong>{displayName}</strong><a className="button secondary" href={href}
          aria-label={'View conferences for ' + displayName}>View conferences</a></li>)}</ul> : <p>No linked children are available on this page.</p>}
      {(cursor || moreChildren) && <nav className="pagination" aria-label="Linked child pages">
        {cursor && <a className="button secondary" href={root}>First page</a>}
        {moreChildren && <a className="button secondary" href={moreChildren}>Next page</a>}
      </nav>}
    </section>}
    {showingList && <>
      <div className="workspace-tools"><a href={root}>Choose another linked child</a></div>
      <h2>Conferences for {child?.displayName}</h2>
      <p className="hint">Cancellations must be confirmed before the conference starts.</p>
      {lists.map(({ operation, label, rows, first, next }) => <section className="panel" aria-labelledby={'conference-' + operation} key={operation}>
        <h3 id={'conference-' + operation}>{label}</h3>
        {rows.length ? <ul className={styles.events} role="list">{rows.map(({ item, href }, index) => <li key={href ?? index}>
          <h4>{item.label}</h4><Details item={item} />
          {href ? <a className="button secondary" href={href} aria-label={
            (operation === 'book' ? 'Review reservation for ' : 'Review cancellation for ') + item.label + ' starting ' +
            showConferenceTime(item.startsAt, item.timezone)}>
            {operation === 'book' ? 'Review reservation' : 'Review cancellation'}
          </a> : <p className="hint">This reservation can no longer be cancelled here.</p>}</li>)}</ul> : <p>{operation === 'book' ? 'No available conference times on this page.' : 'No active reservations on this page.'}</p>}
        {(first || next) && <nav className="pagination" aria-label={label + ' pages'}>
          {first && <a className="button secondary" href={first}>First page</a>}
          {next && <a className="button secondary" href={next}>Next page</a>}
        </nav>}
      </section>)}
    </>}
    {opened?.kind === 'review' && child && selection && <section className="panel" aria-labelledby="conference-review">
      <h2 id="conference-review">{opened.operation === 'book' ? 'Review conference reservation' : 'Review conference cancellation'}</h2>
      <p><strong>Linked child:</strong> {child.displayName}</p>
      <h3>{opened.item.label}</h3><Details item={opened.item} />
      <ConferenceReviewForm school={school.id} selection={selection} operation={opened.operation} />
      <p><a href={childHome}>Back to conferences</a></p>
    </section>}
  </HomeworkFrame>;
}
