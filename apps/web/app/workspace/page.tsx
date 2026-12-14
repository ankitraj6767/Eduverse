import type { Metadata } from 'next';
import Link from 'next/link';
import { ApiError, IncompleteMembershipResponse, memberships } from '../../lib/api';
import { sessionToken } from '../../lib/auth';
import { schoolIdSchema } from '../../lib/contracts';
import { EduverseMark } from '../mark';

export const metadata: Metadata = { title: 'School workspace', robots: { index: false, follow: false } };

export default async function Workspace({ searchParams }: { searchParams: Promise<{ signin?: string; joined?: string | string[] }> }) {
  const query = await searchParams;
  const hint = schoolIdSchema.safeParse(query.joined);
  const token = await sessionToken();
  let schools: Awaited<ReturnType<typeof memberships>> | null = null;
  let accessCheckRetry: string | undefined;
  if (token) {
    try { schools = await memberships(token, {requireCompleteResponse: hint.success}); }
    catch (error) {
      if (!(error instanceof ApiError && error.status === 401)) {
        if (!hint.success || !(error instanceof IncompleteMembershipResponse ||
            (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
            (error instanceof DOMException && error.name === 'TimeoutError'))) throw error;
        // This opaque chooser hint is navigation only; fresh membership
        // still has to be established before any school link is shown.
        accessCheckRetry = '/workspace?' + new URLSearchParams({ joined: hint.data });
      }
    }
  }
  const failed = query.signin === 'failed';
  // The handoff is navigation only. A bookmark cannot establish membership
  // or that an invitation was redeemed.
  const selected = hint.success ? schools?.find((school) => school.id === hint.data) : undefined;
  const listed = selected && schools ? [selected, ...schools.filter((school) => school !== selected)] : schools ?? [];
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
    {(schools || accessCheckRetry) && <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>}</header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <p className="eyebrow">School workspace</p>
      {accessCheckRetry ? <div className="panel">
        <h1>School access could not be checked</h1>
        <p id="school-access-unavailable" role="alert">We couldn’t check your school access right now. Try checking again.</p>
        <a className="button secondary" aria-describedby="school-access-unavailable" href={accessCheckRetry}>Check school access again</a>
      </div> : !schools ? <div className="panel sign-in"><h1>Sign in to Eduverse</h1>
        <p className="lead">Use the account provided by your school to see your workspaces.</p>
        {failed && <p role="alert" className="alert">Sign-in didn’t complete. Try again or contact your school administrator.</p>}
        <form action="/auth/login" method="post"><button className="button" type="submit">Continue to school sign-in <span aria-hidden="true">→</span></button></form>
      </div> : <><h1>Choose a school</h1>
        {schools.length === 0 ? <div className="panel"><h2>No schools are linked yet</h2><p>Ask your school administrator to add your account.</p></div>
          : <ul className="card-grid">{listed.map((school) => <li key={school.id}>
            <Link className="school-card" href={'/workspace/' + school.id} prefetch={school === selected ? false : undefined}>
              <span className="eyebrow">{school === selected ? 'Selected school' : 'School workspace'}</span>
              <strong>{school.displayName}</strong><span>Open workspace <span aria-hidden="true">→</span></span>
            </Link></li>)}</ul>}
      </>}
      {!accessCheckRetry && <p><Link href="/join-school">Join a school with an invitation</Link></p>}
    </main>
  </div>;
}
