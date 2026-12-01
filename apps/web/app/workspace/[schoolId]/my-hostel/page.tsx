import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { memberHostelEnabled, readMemberHostelAllocation } from '../../../../lib/member-hostel-api';
import { memberHostelQuery, memberHostelUrl } from '../../../../lib/member-hostel-contracts';
import { openHostelSelection, sealHostelSelection } from '../../../../lib/member-hostel-ticket';
import { ownStudent } from '../../../../lib/student-homework-api';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from './hostel.module.css';

export const metadata: Metadata = { title: 'My boarding bed', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

function optionalChoice<T>(request: Promise<T>, allowTemporaryFailure: boolean) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return null;
    if (allowTemporaryFailure && ((cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
      (cause instanceof DOMException && cause.name === 'TimeoutError'))) return undefined;
    throw cause;
  });
}
export default async function MyHostelAllocation({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const input = memberHostelQuery.safeParse(await searchParams);
  if (!input.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberHostelEnabled(token, school.id))) notFound();
  const { view, selection } = input.data;
  const requested = selection ? await openHostelSelection(key(), selection, token, school.id) : null;
  if (selection && !requested) notFound();

  // Only the initial chooser can use an independently verified role while the other is unavailable.
  const [own, links] = await academicView(Promise.all([
    view !== 'children' ? optionalChoice(ownStudent(token, school.id), !view) : null,
    view !== 'self' ? optionalChoice(
      linkedChildren(token, school.id, requested?.after, view === 'children' ? CHILD_PAGE_SIZE + 1 : 1), !view) : null,
  ]));
  const choicesUnavailable = !view && (own === undefined || links === undefined);
  const hasChoice = !!own || !!links?.length;
  if ((!view && !hasChoice && !choicesUnavailable) || (view === 'self' && !own) ||
      (view === 'children' && links === null)) notFound();
  const children = links?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selected = requested?.kind === 'child' ? children.find((row) => row.studentId === requested.studentId) : undefined;
  if (requested?.kind === 'child' && !selected) notFound();

  const canRead = view === 'self' || Boolean(selected);
  const result = canRead ? await academicView(readMemberHostelAllocation(token, school.id, selected?.studentId)) : null;
  const picker = view === 'children' && !selected;
  const childOptions = picker ? await Promise.all(children.map(async ({ studentId, displayName }) => ({
    displayName, href: memberHostelUrl(school.id, 'children', await sealHostelSelection(key(), token, school.id,
      { kind: 'child', studentId, after: requested?.after })),
  }))) : [];
  const last = children.at(-1);
  const next = picker && links && links.length > CHILD_PAGE_SIZE && last
    ? memberHostelUrl(school.id, 'children', await sealHostelSelection(key(), token, school.id, { kind: 'page', after: last.studentId }))
    : null;
  const root = memberHostelUrl(school.id);
  const chooser = memberHostelUrl(school.id, 'children');
  const returnToChooser = selected && requested?.after
    ? memberHostelUrl(school.id, 'children', await sealHostelSelection(key(), token, school.id, { kind: 'page', after: requested.after }))
    : chooser;
  const assignment = result?.kind === 'allocated' ? result.value : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="My boarding bed">
    <RevalidatePrivatePage />
    <p className="lead">View one current boarding assignment. To request a change, contact the school.</p>
    {!view && <section className="panel" aria-labelledby="bed-owner">
      <h2 id="bed-owner">Choose whose boarding bed to view</h2>
      {hasChoice && <p className={styles.actions}>
        {own && <a className="button" href={memberHostelUrl(school.id, 'self')}>View my boarding bed</a>}
        {!!links?.length && <a className="button secondary" href={chooser}>Choose a linked child</a>}
      </p>}
      {choicesUnavailable && <>
        <p role="status">{hasChoice ? 'Some boarding choices are unavailable right now.' : 'Boarding choices are unavailable right now.'}</p>
        <p><a href={root}>Check boarding choices again</a></p>
      </>}
    </section>}
    {picker && <section className="panel" aria-labelledby="bed-picker">
      <h2 id="bed-picker">Choose a linked child</h2>
      <p><a href={root}>Back to boarding choices</a></p>
      {childOptions.length ? <ul className="academic-list">{childOptions.map(({ displayName, href }) =>
        <li key={href}><strong>{displayName}</strong><a className="button secondary" href={href}
          aria-label={'View boarding bed for ' + displayName}>View boarding bed</a></li>)}
      </ul> : <p>No linked children are available on this page.</p>}
      {(requested || next) && <nav className="pagination" aria-label="Linked child pages">
        {requested && <a className="button secondary" href={chooser}>First page</a>}
        {next && <a className="button secondary" href={next}>Next page</a>}
      </nav>}
    </section>}
    {result && <section className="panel" aria-labelledby="bed-assignment">
      <h2 id="bed-assignment">{selected && assignment ? 'Assigned boarding bed for ' + selected.displayName : 'Assigned boarding bed'}</h2>
      <p><a href={selected ? returnToChooser : root}>{selected ? 'Choose another linked child' : 'Back to boarding choices'}</a></p>
      {assignment ? <dl className={styles.details}>
        <div><dt>Building</dt><dd>{assignment.buildingLabel}</dd></div>
        <div><dt>Room</dt><dd>{assignment.roomLabel}</dd></div>
        <div><dt>Bed</dt><dd>{assignment.bedCode}</dd></div>
        <div><dt>Assigned on (school-local date)</dt><dd><time dateTime={assignment.allocatedOn}>{assignment.allocatedOn}</time></dd></div>
      </dl> : result.kind === 'unavailable'
        ? <p role="status">Boarding details are unavailable right now. Reload to try again.</p>
        : <p>No current boarding assignment is available for this selection.</p>}
    </section>}
  </HomeworkFrame>;
}
