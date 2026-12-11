import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { IncompleteMemberAnnouncementPage, memberAnnouncementsEnabled, readMemberAnnouncements } from '../../../../lib/member-announcement-api';
import {
  MEMBER_ANNOUNCEMENT_PAGE, memberAnnouncementDetailUrl, memberAnnouncementsQuery, memberAnnouncementsUrl, type AnnouncementSelection,
} from '../../../../lib/member-announcement-contracts';
import { openAnnouncementSelection, sealAnnouncementSelection } from '../../../../lib/member-announcement-ticket';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from './announcements.module.css';

// The native same-origin Sign out form needs Origin; never send a cross-origin referrer.
export const metadata: Metadata = {
  title: 'School announcements', robots: { index: false, follow: false }, referrer: 'same-origin',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

const publication = new Intl.DateTimeFormat('en-GB', {
  dateStyle: 'medium', timeStyle: 'short', timeZone: 'UTC',
});
function optional<T>(request: Promise<T>, tolerateTemporaryFailure = false) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return null;
    if (tolerateTemporaryFailure && ((cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError'))) return undefined;
    throw cause;
  });
}
function Pages({ label, first, next }: { label: string; first?: string; next?: string }) {
  return first || next ? <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav> : null;
}

export default async function MemberAnnouncements({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = memberAnnouncementsQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberAnnouncementsEnabled(token, school.id))) notFound();
  const { view, selection } = query.data;
  const open = selection ? await openAnnouncementSelection(key(), selection, token, school.id) : null;
  if (selection && (!open || open.kind === 'notice' || (view === 'children' ? open.kind === 'feed' : open.kind !== 'feed'))) notFound();
  const showingChildren = view === 'children';
  const childAfter = open?.kind === 'children' || open?.kind === 'child' ? open.childAfter : undefined;
  const [own, links] = await academicView(Promise.all([
    showingChildren ? null : optional(ownStudent(token, school.id)),
    // A partial linked-child page cannot bind a chooser or an exact child feed.
    // The independently scoped school feed may still load if its optional preview fails.
    optional(linkedChildren(token, school.id, childAfter, showingChildren ? CHILD_PAGE_SIZE + 1 : 1,
      { requireCompleteResponse: true }), true),
  ]));
  if (showingChildren && links === null) notFound();
  const root = memberAnnouncementsUrl(school.id);
  if (showingChildren && links === undefined) return (
    <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="School announcements">
      <RevalidatePrivatePage />
      <section className="panel" aria-labelledby="announcement-link-scope-unavailable">
        <h2 id="announcement-link-scope-unavailable">Linked child choices are temporarily unavailable</h2>
        <p role="alert">We couldn’t check the linked children for this view. No child announcements are shown.</p>
        <div className={styles.actions}>
          <a className="button secondary" href={memberAnnouncementsUrl(school.id, true, selection)}>Check linked child choices again</a>
          <a href={root}>Back to my announcements</a>
        </div>
      </section>
    </HomeworkFrame>
  );
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selected = open?.kind === 'child' ? children.find((row) => row.studentId === open.child) : undefined;
  if (open?.kind === 'child' && !selected) notFound();

  const showFeed = !showingChildren || Boolean(selected);
  const after = open?.kind === 'feed' || open?.kind === 'child' ? open.after : undefined;
  // Honest audience boundaries: ordinary members see school-wide notices; class data is only for verified own or exact child.
  const records = showFeed ? await academicView(readMemberAnnouncements(token, school.id, {
    child: selected?.studentId, after, allowClass: Boolean(selected || own),
  }).catch((cause: unknown) => {
    if (cause instanceof IncompleteMemberAnnouncementPage ||
        (cause instanceof ApiError && cause.status >= 500 && cause.status <= 599) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
    throw cause;
  })) : [];
  const visible = records?.slice(0, MEMBER_ANNOUNCEMENT_PAGE) ?? [];
  const last = visible.at(-1);
  const indexed = visible.length > 1;
  const notices = await Promise.all(visible.map(async (notice, index) => ({
    notice, number: index + 1, anchor: 'published-notice-' + (index + 1),
    audience: notice.audience === 'CLASS' ? 'Current class' : 'School-wide',
    href: memberAnnouncementDetailUrl(school.id, await sealAnnouncementSelection(key(), token, school.id,
      { kind: 'notice', cursor: notice.cursor, audience: notice.audience,
        context: selected ? { kind: 'child', child: selected.studentId, childAfter, after } : { kind: 'feed', after } })),
  })));
  const picker = memberAnnouncementsUrl(school.id, true);
  const ticket = async (target: AnnouncementSelection) => memberAnnouncementsUrl(school.id, target.kind !== 'feed',
    await sealAnnouncementSelection(key(), token, school.id, target));
  const returnToPicker = selected && childAfter
    ? await ticket({ kind: 'children', childAfter }) : picker;
  const options = !showFeed ? await Promise.all(children.map(async ({ studentId, displayName }) => ({
    displayName, href: await ticket({ kind: 'child', child: studentId, childAfter }),
  }))) : [];
  const nextChild = !showFeed && links && links.length > CHILD_PAGE_SIZE && children.length
    ? await ticket({ kind: 'children', childAfter: children[children.length - 1].studentId }) : undefined;
  const first = after ? selected ? await ticket({ kind: 'child', child: selected.studentId, childAfter }) : root : undefined;
  const next = last && records && records.length > visible.length ? await ticket(selected
    ? { kind: 'child', child: selected.studentId, childAfter, after: last.cursor } : { kind: 'feed', after: last.cursor }) : undefined;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="School announcements">
    <RevalidatePrivatePage />
    <p className="lead">Read published notices in the school portal. This page does not send email, text, or push notifications.</p>
    {!showFeed && <section className="panel" aria-labelledby="announcement-picker">
      <h2 id="announcement-picker">Choose a linked child</h2>
      <p><a href={root}>Back to my announcements</a></p>
      {options.length ? <ul className="academic-list">{options.map(({ displayName, href }) =>
        <li key={href}><strong>{displayName}</strong>
          <a className="button secondary" href={href} aria-label={'View announcements for ' + displayName}>View announcements</a></li>)}
      </ul> : <p>No linked children are available on this page.</p>}
      <Pages label="Linked child pages" first={childAfter ? picker : undefined} next={nextChild} />
    </section>}
    {showFeed && records === null && <section className="panel" aria-labelledby="announcements-unavailable">
      <h2 id="announcements-unavailable">Announcements are temporarily unavailable</h2>
      <p id="announcements-retry-help" role="alert">We couldn’t load this announcement page. Try again to check the same view.</p>
      <a className="button secondary" aria-describedby="announcements-retry-help"
        href={memberAnnouncementsUrl(school.id, showingChildren, selection)}>Retry announcements</a>
      {selected ? <nav className={styles.actions} aria-label="Announcement views">
        <a href={returnToPicker}>Choose another linked child</a><a href={root}>Back to my announcements</a>
      </nav> : !!links?.length && <p><a href={picker} className="button secondary">Choose a linked child</a></p>}
    </section>}
    {showFeed && records !== null && <section className="panel" aria-labelledby="announcements-feed">
      <h2 id="announcements-feed">{selected ? 'Announcements for ' + selected.displayName : own ? 'School and current class notices' : 'School-wide notices'}</h2>
      {selected ? <nav className={styles.actions} aria-label="Announcement views">
        <a href={returnToPicker}>Choose another linked child</a><a href={root}>Back to my announcements</a>
      </nav> : !!links?.length && <p><a href={picker} className="button secondary">Choose a linked child</a></p>}
      {!showingChildren && links === undefined && <>
        <p role="status">Linked child choices are temporarily unavailable.</p>
        <p><a href={memberAnnouncementsUrl(school.id, false, selection)}>Check linked child choices again</a></p>
      </>}
      {indexed && <nav className={styles.noticeIndex} aria-label="Notices on this page">
        <details>
          <summary>Find a notice on this page</summary>
          <ol>{notices.map(({ notice, number, anchor, audience }) => <li key={anchor}>
            <a href={'#' + anchor} aria-label={notice.title + ' · ' + audience + ' · Notice ' + number + ' on this page'}>{notice.title}</a>
            {' · '}{audience}
          </li>)}</ol>
        </details>
      </nav>}
      {notices.length ? <ul className={styles.notices} role="list">{notices.map(({ notice, number, anchor, audience, href }) =>
        <li className={styles.notice} key={anchor}>
          <p className="eyebrow">{audience}</p>
          <h3 id={indexed ? anchor : undefined} tabIndex={indexed ? -1 : undefined}>{notice.title}</h3>
          <p className="hint">Published <time dateTime={notice.publishedAt}>{publication.format(new Date(notice.publishedAt))} UTC</time></p>
          <p className={styles.plain}>{notice.body}</p>
          <p><a className="text-link" href={href}
            aria-label={'Open notice ' + notice.title + ' · ' + audience + ' · Notice ' + number + ' on this page'}>Open notice</a></p>
        </li>)}
      </ul> : <p>{after ? 'No more published notices are available on this page.' : 'There are no published notices for this view.'}</p>}
      <Pages label="Announcement pages" first={first} next={next} />
    </section>}
  </HomeworkFrame>;
}
