import type { Metadata } from 'next';
import Link from 'next/link';
import { sessionToken } from '../../lib/auth';
import { EduverseMark } from '../mark';
import { JoinForm } from './form';

export const metadata: Metadata = { title: 'Join a school', robots: { index: false, follow: false } };

export default async function JoinSchoolPage() {
  const access = await sessionToken();
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link></header>
    <main id="content" className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link></nav>
      <div className="panel sign-in">
        <h1>Join a school</h1>
        <p className="lead">Use the account with the verified email address your school invited.</p>
        {access && <JoinForm />}
        <form action="/auth/login?join=1" method="post">
          <button className={access ? 'button secondary' : 'button'} type="submit">
            {access ? 'Sign in again' : 'Sign in to use an invitation'}
          </button>
        </form>
      </div>
    </main>
  </div>;
}
