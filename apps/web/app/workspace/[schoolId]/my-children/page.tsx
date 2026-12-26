import type { Metadata } from 'next';
import { notFound, redirect } from 'next/navigation';
import { ZodError } from 'zod';
import { ApiError, memberships } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { key } from '../../../../lib/auth';
import { memberConferencesEnabled } from '../../../../lib/member-conference-api';
import { memberConferenceUrl } from '../../../../lib/member-conference-contracts';
import { sealMemberConference } from '../../../../lib/member-conference-ticket';
import { getMemberLibraryReservationCapability } from '../../../../lib/member-library-reservation-api';
import { libraryReservationUrl } from '../../../../lib/member-library-reservation-contracts';
import { sealLibraryReservation } from '../../../../lib/member-library-reservation-ticket';
import { getMemberRecognitionCaps } from '../../../../lib/member-recognition-api';
import { memberRecognitionUrl } from '../../../../lib/member-recognition-contracts';
import { sealMemberRecognition } from '../../../../lib/member-recognition-ticket';
import { memberTransportEnabled } from '../../../../lib/member-transport-api';
import { memberTransportUrl } from '../../../../lib/member-transport-contracts';
import { sealTransportSelection } from '../../../../lib/member-transport-ticket';
import { linkedChildren } from '../../../../lib/guardian-api';
import { familyReportUrl, orderedLinkedReportChildren } from '../../../../lib/family-report-card-contracts';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { EduverseMark } from '../../../mark';
import { LinkedChildrenHistoryGuard } from './history-guard';

export const metadata: Metadata = { title: 'My children', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';
const recognitionAction = 'View positive recognition';
const reservationAction = 'View library reservations';
const conferenceAction = 'View conferences';
const transportAction = 'View transport stop';
const reportAction = 'View released reports';

export default async function ChildrenPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ after?: string }>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const { after } = await searchParams;
  if (!id.success || (after !== undefined && !schoolIdSchema.safeParse(after).success)) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const readRoster = async () => {
    try {
      const current = await linkedChildren(token, id.data, after, CHILD_PAGE_SIZE + 1, { requireCompleteResponse: true });
      // Validate the entire page, including the hidden lookahead, before any
      // capability reads, selection tickets, names or pagination can rely on it.
      return orderedLinkedReportChildren(current, after) ? current : null;
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      if (error instanceof ZodError || error instanceof SyntaxError ||
          (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }
  };
  const school = await (async () => {
    try {
      const current = (await memberships(token)).find((item) => item.id === id.data);
      if (!current) notFound();
      return current;
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      throw error;
    }
  })();
  const initialChildren = await readRoster();
  const rows = initialChildren ?? [];
  const initialVisible = rows.slice(0, CHILD_PAGE_SIZE);
  // The optional transport capability is independent of the other links; start
  // it alongside those reads, and never before a complete populated roster.
  const transportEnabled = initialVisible.length ? memberTransportEnabled(token, school.id).catch(() => false) : false;
  const reservationCapability = rows.length ? await getMemberLibraryReservationCapability(token, school.id).catch(() => null) : null;
  const recognitionCaps = rows.length ? await getMemberRecognitionCaps(token, school.id).catch(() => null) : null;
  const conferencesEnabled = initialVisible.length ? await memberConferencesEnabled(token, school.id).catch(() => false) : false;
  const canOpenTransport = await transportEnabled;
  // Optional capability reads can wait after the first roster snapshot.
  // Re-read the same private page, including the hidden lookahead, before
  // minting any child selection tickets or sending any child names/actions.
  const children = initialVisible.length ? await readRoster() : initialChildren;
  const visibleChildren = (children ?? []).slice(0, CHILD_PAGE_SIZE);
  const sameRoster = children !== null && children.length === rows.length &&
    children.every(({studentId, displayName}, index) =>
      studentId === rows[index]?.studentId && displayName === rows[index]?.displayName);
  const canOpenReportChoices = sameRoster;
  const childReservations = sameRoster && reservationCapability?.canReadLinkedChildren ? await Promise.all(visibleChildren.map(async ({ studentId }) =>
    libraryReservationUrl(school.id, await sealLibraryReservation(key(), token, school.id,
      { kind: 'child', child: studentId, childAfter: after })))) : [];
  const childRecognition = sameRoster && recognitionCaps?.canReadLinkedChildren ? await Promise.all(visibleChildren.map(async ({studentId}) =>
    memberRecognitionUrl(school.id, await sealMemberRecognition(key(), token, school.id,
      {kind:'list', owner:{kind:'child',child:studentId,childAfter:after}})))) : [];
  const childConferences = sameRoster && conferencesEnabled ? await Promise.all(visibleChildren.map(async ({ studentId }) =>
    memberConferenceUrl(school.id, await sealMemberConference(key(), token, school.id,
      { kind: 'child', child: studentId, childAfter: after?.toLowerCase() })))) : [];
  const childStops = sameRoster && canOpenTransport ? await Promise.all(visibleChildren.map(async ({ studentId }) =>
    memberTransportUrl(school.id, 'children', await sealTransportSelection(key(), token, school.id,
      { kind: 'child', studentId, after: after?.toLowerCase() })))) : [];
  const spokenNames = visibleChildren.map(({displayName}) => displayName.normalize('NFC').trim().replace(/\s+/gu, ' '));
  const nameCounts = new Map<string, number>();
  for (const name of spokenNames) {
    const comparable = name.toLowerCase();
    nameCounts.set(comparable, (nameCounts.get(comparable) ?? 0) + 1);
  }
  const base = '/workspace/' + school.id + '/my-children';
  const reload = base + (after ? '?' + new URLSearchParams({ after }) : '');
  return <div className="page-shell">
    <header className="masthead"><a className="wordmark" href="/"><EduverseMark />Eduverse</a>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <LinkedChildrenHistoryGuard />
    <p id="checking-linked-children-access" className="workspace-main" role="status" hidden>Checking current school access…</p>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><a href="/workspace">School workspaces</a>
        <span aria-hidden="true">/</span><a href={'/workspace/' + school.id}>{school.displayName}</a></nav>
      <p className="eyebrow">{school.displayName}</p><h1>My children</h1>
      <section className="panel" aria-labelledby="children-heading">
        <h2 id="children-heading">Linked students</h2>
        {children === null ? <>
          <p id="linked-children-unavailable" role="alert">We couldn’t check your linked students. Reload this page to check again.</p>
          <a className="button secondary" aria-describedby="linked-children-unavailable"
            href={reload}>Reload linked students</a>
        </> : visibleChildren.length ? <ul className="academic-list" role="list">{visibleChildren.map((child,index) => {
          const name = spokenNames[index]!;
          const ordinal = 'linked student ' + (index + 1) + ' on this page';
          const label = !name ? ordinal : nameCounts.get(name.toLowerCase()) === 1 ? name : name + ', ' + ordinal;
          return <li key={child.studentId}><strong>{child.displayName}</strong>
            {sameRoster && childRecognition[index] && <a className="button secondary" href={childRecognition[index]}
              aria-label={recognitionAction + ' for ' + label}>{recognitionAction}</a>}
            {sameRoster && childReservations[index] && <a className="button secondary" href={childReservations[index]}
              aria-label={reservationAction + ' for ' + label}>{reservationAction}</a>}
            {sameRoster && childConferences[index] && <a className="button secondary" href={childConferences[index]}
              aria-label={conferenceAction + ' for ' + label}>{conferenceAction}</a>}
            {canOpenReportChoices && <a className="button secondary" referrerPolicy="no-referrer"
              href={familyReportUrl(school.id,{mode:'children',child:child.studentId,childAfter:after})}
              aria-label={reportAction + ' for ' + label}>{reportAction}</a>}
            {sameRoster && childStops[index] && <a className="button secondary" href={childStops[index]}
              aria-label={transportAction + ' for ' + label}>{transportAction}</a>}
          </li>;
        })}</ul> :
          <p className="hint">{after ? 'No additional students are linked on this page.' : 'No students are linked to your account in this school.'}</p>}
        {visibleChildren.length > 0 && !sameRoster && <p role="status">The linked students changed. <a href={reload}>Reload available actions</a>.</p>}
        {children !== null && (after || children.length > CHILD_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Linked student pages">
          {after && <a className="button secondary" href={base}>First page</a>}
          {children.length > CHILD_PAGE_SIZE && <a className="button secondary" href={base + '?' + new URLSearchParams({ after: children[CHILD_PAGE_SIZE - 1].studentId })}>Next page</a>}
        </nav>}
      </section>
    </main>
  </div>;
}
