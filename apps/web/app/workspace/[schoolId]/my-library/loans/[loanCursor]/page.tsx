import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { memberLibraryAvailable } from '../../../../../../lib/member-library-api';
import { linkedChildren } from '../../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../../lib/guardian-contracts';
import { exactLinkedMemberLibraryLoan, exactOwnLibraryLoan } from '../../../../../../lib/member-library-loan-api';
import { memberLibraryLoanPointQuery, memberLibraryLoanPointUrl, memberLibraryLoanUrl } from '../../../../../../lib/member-library-loan-contracts';
import { isMemberOwnLoanCursor } from '../../../../../../lib/member-own-loan-exact';
import { ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Library loan status', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

function currentRead<T>(request: Promise<T>) {
  return academicView(request.catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return undefined;
  }));
}

export default async function LoanStatus({ params, searchParams }: {
  params: Promise<{ schoolId: string; loanCursor: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, loanCursor } = await params;
  const input = memberLibraryLoanPointQuery.safeParse(await searchParams);
  if (!isMemberOwnLoanCursor(loanCursor) || !input.success || (input.data.after && input.data.after >= loanCursor)) notFound();
  const { child, childAfter, after } = input.data;
  const { school, token } = await signedSchool(schoolId);
  if (!await academicView(memberLibraryAvailable(token, school.id))) notFound();
  const linked = async (student: string) => {
    const rows = await currentRead(linkedChildren(token, school.id, childAfter, CHILD_PAGE_SIZE + 1, { requireCompleteResponse: true }));
    if (!rows) return false;
    if (rows.filter(({ studentId }) => studentId === student).length !== 1 ||
        !rows.slice(0, CHILD_PAGE_SIZE).some(({ studentId }) => studentId === student)) notFound();
    return true;
  };
  const loan = await (async () => {
    if (child) {
      if (!await linked(child)) return undefined;
      const observed = await currentRead(exactLinkedMemberLibraryLoan(token, school.id, child, loanCursor));
      return observed && await linked(child) ? observed : undefined;
    }
    await academicView(ownStudent(token, school.id));
    return currentRead(exactOwnLibraryLoan(token, school.id, loanCursor));
  })();
  if (loan === null) notFound();

  const history = memberLibraryLoanUrl(school.id, { view: child ? 'children' : 'self', child, childAfter, after });
  const current = memberLibraryLoanPointUrl(school.id, loanCursor, input.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Library loan status">
    <RevalidatePrivatePage />
    <p><a href={history}>{child ? 'Back to this child’s loans' : 'Back to my loans'}</a></p>
    {loan === undefined ? <section className="panel" aria-labelledby="own-loan-unavailable">
      <h2 id="own-loan-unavailable">Loan status unavailable</h2>
      <p role="alert">The current due or return status could not be verified. No loan details are shown.</p>
      <a href={current} className="button secondary">Check again</a>
    </section> : <section className="panel" aria-labelledby="own-loan-title">
      <h2 id="own-loan-title">{loan.title}</h2>
      <dl>
        <div><dt>Checked out</dt><dd><time dateTime={loan.issuedOn}>{loan.issuedOn}</time></dd></div>
        <div><dt>Due date</dt><dd><time dateTime={loan.dueOn}>{loan.dueOn}</time></dd></div>
        <div><dt>Returned</dt><dd>{loan.returnedOn ? <time dateTime={loan.returnedOn}>{loan.returnedOn}</time> : 'No return recorded'}</dd></div>
      </dl>
      <p>Dates use the school’s local calendar. This check does not return or renew the book.</p>
      <a href={current} className="button secondary">Check current status again</a>
    </section>}
  </HomeworkFrame>;
}
