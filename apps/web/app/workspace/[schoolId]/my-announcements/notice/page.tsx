import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { exactMemberAnnouncement, IncompleteMemberNotice, memberAnnouncementsEnabled } from '../../../../../lib/member-announcement-api';
import {
  memberAnnouncementDetailQuery, memberAnnouncementDetailUrl, memberAnnouncementsUrl,
} from '../../../../../lib/member-announcement-contracts';
import { openAnnouncementSelection, sealAnnouncementSelection } from '../../../../../lib/member-announcement-ticket';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import styles from '../announcements.module.css';

// The native same-origin Sign out form needs Origin; never send a cross-origin referrer.
export const metadata: Metadata = {
  title: 'Private school announcement', robots: { index: false, follow: false }, referrer: 'same-origin',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';
const publishedInUtc = new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'UTC' });

function incomplete(cause: unknown) {
  return (cause instanceof ApiError && cause.status >= 500 && cause.status <= 599) ||
    (cause instanceof DOMException && cause.name === 'TimeoutError') || cause instanceof SyntaxError ||
    cause instanceof ZodError || cause instanceof IncompleteMemberNotice;
}

export default async function MemberAnnouncementDetail({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = memberAnnouncementDetailQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const secret = key();
  const selected = await openAnnouncementSelection(secret, query.data.selection, token, school.id);
  if (selected?.kind !== 'notice') notFound();
  const { context, cursor, audience } = selected;

  // The only lookup is the ordinary recipient feed, narrowed to one exact row.
  // It independently requires current school membership and a live published
  // audience, checks own student or selected child and year in native code,
  // and rechecks the child relation there. A ticket does not grant authority.
  const response = await academicView((async () => {
    if (!await memberAnnouncementsEnabled(token, school.id)) notFound();
    return { exact: await exactMemberAnnouncement(token, school.id,
      { cursor, audience, child: context.kind === 'child' ? context.child : undefined }) };
  })().catch((cause: unknown) => {
    if (incomplete(cause)) return null;
    throw cause;
  }));
  if (response && !response.exact) notFound();
  const notice = response?.exact;
  const pageContext = context.kind === 'child' ? context :
    context.after ? { kind: 'feed' as const, after: context.after } : undefined;
  const back = memberAnnouncementsUrl(school.id, context.kind === 'child',
    pageContext ? await sealAnnouncementSelection(secret, token, school.id, pageContext) : undefined);
  // Do not mint a refreshed detail token here. Reload checks the same expiring
  // original selection, and a removed notice cannot be replaced by a later row.
  const retry = memberAnnouncementDetailUrl(school.id, query.data.selection);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="School announcement">
    <RevalidatePrivatePage />
    <p><a className="button secondary" href={back}>Back to announcement list</a></p>
    {notice ? <section className="panel" aria-labelledby="exact-announcement">
      <p className="eyebrow">{notice.audience === 'CLASS' ? 'Current class' : 'School-wide'}</p>
      <h2 id="exact-announcement">{notice.title}</h2>
      <p className="hint">Published <time dateTime={notice.publishedAt}>{publishedInUtc.format(new Date(notice.publishedAt))} UTC</time></p>
      <p className={styles.plain}>{notice.body}</p>
    </section> : <section className="panel" aria-labelledby="announcement-check">
      <h2 id="announcement-check">Announcement temporarily unavailable</h2>
      <p role="status">We couldn’t verify this announcement right now. Its text won’t appear until it can be checked.</p>
      <p><a className="button secondary" href={retry}>Check this announcement again</a></p>
    </section>}
  </HomeworkFrame>;
}
