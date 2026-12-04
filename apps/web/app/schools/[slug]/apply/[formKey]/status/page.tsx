import { notFound } from 'next/navigation';
import type { Metadata } from 'next';
import { verifiedApplicantStatus } from '../../../../../../lib/applicant-api';
import { formRoute, verifiedApplicantStatusPath } from '../../../../../../lib/applicant-contracts';
import { sessionToken } from '../../../../../../lib/auth';
import { RevalidatePrivatePage } from '../../../../../workspace/[schoolId]/my-report-cards/print-controls';
import { EduverseMark } from '../../../../../mark';

// Keep the real Origin on the first-party form POST without sending a cross-site Referer.
export const metadata: Metadata = {title: 'Verified application status', robots: {index: false, follow: false}, referrer: 'same-origin'};
export const dynamic = 'force-dynamic';

const outcomes = {OPEN:'Under review',ADMITTED:'Approved',REJECTED:'Not approved',WITHDRAWN:'Withdrawn'} as const;
const format = new Intl.DateTimeFormat('en-IN', {dateStyle: 'medium', timeStyle: 'medium', timeZone: 'UTC'});

export default async function ApplicantVerifiedStatusPage({params}: {params: Promise<{slug: string; formKey: string}>}) {
  const scope = formRoute.safeParse(await params);
  if (!scope.success) notFound();
  const {slug,formKey} = scope.data;
  const token = await sessionToken();
  const current = await verifiedApplicantStatus(token ?? '',slug,formKey);
  if (current.kind === 'missing') notFound();

  const here = verifiedApplicantStatusPath(scope.data);
  const application = '/schools/' + slug + '/apply/' + formKey;
  const signIn = '/auth/login?' + new URLSearchParams({applySchool:slug,applyForm:formKey,applyView:'verified-status'});
  return <div className="page-shell">
    <RevalidatePrivatePage />
    <header className="masthead"><a className="wordmark" href="/"><EduverseMark />Eduverse</a></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <p className="eyebrow">Admissions</p>
      <h1>Verified application status</h1>
      <section className="panel" aria-label="Application status details">
        {current.kind === 'found' ? <>
          <p className="lead">{outcomes[current.status.outcome]}</p>
          <dl><dt>Submitted at</dt><dd><time dateTime={current.status.submittedAt}>{format.format(new Date(current.status.submittedAt))} UTC</time></dd></dl>
          {current.status.outcome === 'ADMITTED' && <p>Approval does not confirm enrollment. Contact the school for next steps.</p>}
          <p>This status view does not show your reference number or documents.</p>
          <p><a className="text-link" href={here}>Check status again</a></p>
        </> : current.kind === 'sign-in' ? <>
          <p role="status">Sign in with the same verified account you used to apply.</p>
          <form action={signIn} method="post"><button className="button" type="submit">Sign in with your verified account</button></form>
        </> : <>
          <p role="alert">We couldn’t verify the current status. Try checking again before resubmitting an application.</p>
          <p><a className="button secondary" href={here}>Check status again</a></p>
        </>}
        <p><a className="text-link" href={application}>Back to your application</a></p>
      </section>
    </main>
  </div>;
}
