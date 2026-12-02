import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { memberLibraryAvailable } from '../../../../../../lib/member-library-api';
import { exactOwnLibraryLoan } from '../../../../../../lib/member-library-loan-api';
import { memberLibraryLoanUrl } from '../../../../../../lib/member-library-loan-contracts';
import { isMemberOwnLoanCursor } from '../../../../../../lib/member-own-loan-exact';
import { ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Library loan status', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function OwnLoanStatus({ params }: {
  params: Promise<{ schoolId: string; loanCursor: string }>;
}) {
  const { schoolId, loanCursor } = await params;
  if (!isMemberOwnLoanCursor(loanCursor)) notFound();
  const { school, token } = await signedSchool(schoolId);
  if (!await academicView(memberLibraryAvailable(token, school.id))) notFound();
  await academicView(ownStudent(token, school.id));
  const loan = await academicView(exactOwnLibraryLoan(token, school.id, loanCursor).catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return undefined;
  }));
  if (loan === null) notFound();

  const history = memberLibraryLoanUrl(school.id, { view: 'self' });
  const current = memberLibraryLoanUrl(school.id) + '/' + loanCursor;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Library loan status">
    <RevalidatePrivatePage />
    <p><a href={history}>Back to my loans</a></p>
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
