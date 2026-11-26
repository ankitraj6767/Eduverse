import type { Metadata } from 'next';
import Link from 'next/link';
import { ApiError, memberships } from '../../lib/api';
import { sessionToken } from '../../lib/auth';
import { EduverseMark } from '../mark';

export const metadata: Metadata = { title: 'School workspace', robots: { index: false, follow: false } };

export default async function Workspace({ searchParams }: { searchParams: Promise<{ signin?: string; joined?: string }> }) {
  const token = await sessionToken();
  let schools: Awaited<ReturnType<typeof memberships>> | null = null;
  if (token) {
    try { schools = await memberships(token); }
    catch (e) { if (!(e instanceof ApiError && e.status === 401)) throw e; }
  }
  const query = await searchParams;
  const failed = query.signin === 'failed';
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
    {schools && <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>}</header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <p className="eyebrow">School workspace</p>
      {!schools ? <div className="panel sign-in"><h1>Sign in to Eduverse</h1>
        <p className="lead">Use the account provided by your school to see your workspaces.</p>
        {failed && <p role="alert" className="alert">Sign-in didn’t complete. Try again or contact your school administrator.</p>}
        <form action="/auth/login" method="post"><button className="button" type="submit">Continue to school sign-in <span aria-hidden="true">→</span></button></form>
      </div> : <><h1>Choose a school</h1>
        {schools.length === 0 ? <div className="panel"><h2>No schools are linked yet</h2><p>Ask your school administrator to add your account.</p></div>
          : <ul className="card-grid">{schools.map((school) => <li key={school.id}><Link className="school-card" href={'/workspace/' + school.id}><span className="eyebrow">School workspace</span><strong>{school.displayName}</strong><span>Open workspace <span aria-hidden="true">→</span></span></Link></li>)}</ul>}
      </>}
      {schools && query.joined === '1' && <p role="status" className="success">Open your school below. What you can see depends on your school access.</p>}
      <p><Link href="/join-school">Join a school with an invitation</Link></p>
    </main>
  </div>;
}
