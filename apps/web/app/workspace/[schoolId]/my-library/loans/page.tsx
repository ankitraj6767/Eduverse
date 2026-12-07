import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { linkedChildren } from '../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { memberLibraryAvailable } from '../../../../../lib/member-library-api';
import { memberLibraryLoans, UnverifiedLibraryLoanHistory } from '../../../../../lib/member-library-loan-api';
import {
  MEMBER_LIBRARY_LOAN_PAGE, memberLibraryLoanPointUrl, memberLibraryLoanQuery, memberLibraryLoanUrl, type MemberLibraryLoanQuery,
} from '../../../../../lib/member-library-loan-contracts';
import { memberLibraryUrl } from '../../../../../lib/member-library-contracts';
import { ownStudent } from '../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import styles from './loans.module.css';

export const metadata: Metadata = { title: 'Library loan history', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

function optional<T>(request: Promise<T>) {
  return request.catch((cause: unknown) => {
    if (cause instanceof ApiError && (cause.status === 403 || cause.status === 404)) return null;
    throw cause;
  });
}

function Pages({ first, next, label }: { first?: string; next?: string; label: string }) {
  return first || next ? <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav> : null;
}
export default async function LibraryLoanHistory({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const filter = memberLibraryLoanQuery.safeParse(await searchParams);
  if (!filter.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!await academicView(memberLibraryAvailable(token, school.id))) notFound();
  const { view, child, childAfter, after } = filter.data;
  const [own, linked] = await academicView(Promise.all([
    view !== 'children' ? optional(ownStudent(token, school.id)) : null,
    view !== 'self' && !child ? optional(linkedChildren(token, school.id, childAfter, view === 'children' ? CHILD_PAGE_SIZE + 1 : 1)) : null,
  ]));
  if ((!view && !own && !linked?.length) || (view === 'self' && !own) || (view === 'children' && !child && linked === null)) notFound();
  const children = linked?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const lastChild = children.at(-1);
  const exactLinkedChild = async (student: string) => {
    const proof = await academicView(linkedChildren(token, school.id, childAfter, CHILD_PAGE_SIZE + 1,
      { requireCompleteResponse: true })).catch((cause: unknown) => {
      if ((cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status)) ||
          (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
      throw cause;
    });
    if (proof === null) return null;
    const selected = proof.slice(0, CHILD_PAGE_SIZE).find(({ studentId }) => studentId === student);
    if (!selected || proof.filter(({ studentId }) => studentId === student).length !== 1) notFound();
    return selected;
  };
  let selected = child ? await exactLinkedChild(child) : null;
  const canRead = view === 'self' || Boolean(child);
  // Do not query history on the landing or linked-child picker. The API independently verifies the exact relationship.
  let results = canRead && (!child || selected) ? await academicView(memberLibraryLoans(token, school.id, { child, after })).catch((cause: unknown) => {
    if (cause instanceof UnverifiedLibraryLoanHistory || (cause instanceof ApiError && [502, 503, 504].includes(cause.status)) ||
        (cause instanceof DOMException && cause.name === 'TimeoutError')) return null;
    throw cause;
  }) : canRead ? null : [];
  // Empty data is not proof that an earlier relationship remains active.
  // Recheck the same cursor after the history read, before showing any status or names.
  if (child && results !== null) {
    selected = await exactLinkedChild(child);
    if (!selected) results = null;
  }
  const page = results?.slice(0, MEMBER_LIBRARY_LOAN_PAGE) ?? [];
  const last = page.at(-1);
  const route = (query: MemberLibraryLoanQuery = {}) => memberLibraryLoanUrl(school.id, query);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Library loan history">
    <RevalidatePrivatePage />
    <p><a href={memberLibraryUrl(school.id)}>Back to school library catalog</a></p>
    <p className="lead">Review checkout, due, and return dates in the school’s local calendar. This page cannot renew, return, or reserve books.</p>
    {!view && <section className="panel" aria-labelledby="loan-owner">
      <h2 id="loan-owner">Choose whose loans to view</h2>
      <p className={styles.actions}>
        {own && <a className="button" href={route({ view: 'self' })}>View my loans</a>}
        {!!linked?.length && <a className="button secondary" href={route({ view: 'children' })}>Choose a linked child</a>}
      </p>
    </section>}
    {view === 'children' && !child && <section className="panel" aria-labelledby="loan-picker">
      <h2 id="loan-picker">Choose a linked child</h2>
      <p><a href={route()}>Back to loan choices</a></p>
      {children.length ? <ul className="academic-list">{children.map((row) => <li key={row.studentId}>
        <strong>{row.displayName}</strong>
        <a className="button secondary" href={route({ view, child: row.studentId, childAfter })}
          aria-label={'View loans for ' + row.displayName}>View loans</a>
      </li>)}</ul> : <p>No linked children are available on this page.</p>}
      <Pages label="Linked child pages" first={childAfter && route({ view })}
        next={linked && linked.length > CHILD_PAGE_SIZE && lastChild ? route({ view, childAfter: lastChild.studentId }) : undefined} />
    </section>}
    {canRead && <section className="panel" aria-labelledby="loan-records">
      <h2 id="loan-records">{selected && results !== null ? 'Loans for ' + selected.displayName : child ? 'Linked child loans' : 'My loans'}</h2>
      <p><a href={view === 'children' ? route({ view, childAfter }) : route()}>
        {view === 'children' ? 'Choose another linked child' : 'Back to loan choices'}
      </a></p>
      {results === null ? <>
        <p role="status">This loan history page could not be verified. No loan records are shown.</p>
        <a className="button secondary" referrerPolicy="no-referrer" href={route({ view, child, childAfter, after })}>Retry this loan history page</a>
      </> : page.length ? <ul className={styles.loans} role="list">{page.map((loan) => <li className={styles.loan} key={loan.cursor}>
        <h3>{loan.title}</h3>{loan.author && <p>{loan.author}</p>}
        <dl>
          <div><dt>Checked out</dt><dd><time dateTime={loan.issuedOn}>{loan.issuedOn}</time></dd></div>
          <div><dt>Due date</dt><dd><time dateTime={loan.dueOn}>{loan.dueOn}</time></dd></div>
          <div><dt>Returned</dt><dd>{loan.returnedOn ? <time dateTime={loan.returnedOn}>{loan.returnedOn}</time> : 'No return recorded'}</dd></div>
        </dl>
        <p><a className="button secondary" referrerPolicy="no-referrer"
          href={memberLibraryLoanPointUrl(school.id, loan.cursor, { child: selected?.studentId, childAfter, after })}
          aria-label={'Check due and return status for ' + loan.title}>Check due and return status</a></p>
      </li>)}</ul> : <p>{after ? 'No additional loans are recorded on this page.' : 'No library loans have been recorded.'}</p>}
      {results !== null && <Pages label="Library loan pages" first={after && route({ view, child, childAfter })}
        next={results.length > MEMBER_LIBRARY_LOAN_PAGE && last ? route({ view, child, childAfter, after: last.cursor }) : undefined} />}
    </section>}
  </HomeworkFrame>;
}
