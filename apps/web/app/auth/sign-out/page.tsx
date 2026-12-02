import type { Metadata } from 'next';
import { redirect } from 'next/navigation';
import { sessionToken } from '../../../lib/auth';
import { EduverseMark } from '../../mark';

// Use a clean document for the native POST without relaxing the logout guard
// or the original private page's referrer policy.
export const metadata: Metadata = {
  title: 'Sign out of Eduverse',
  robots: { index: false, follow: false },
  referrer: 'same-origin',
};
export const dynamic = 'force-dynamic';

export default async function ConfirmSignOut() {
  if (!await sessionToken()) redirect('/workspace');

  return <div className="page-shell">
    <header className="masthead"><a className="wordmark" href="/"><EduverseMark />Eduverse</a></header>
    <main id="content" className="workspace-main">
      <section className="panel sign-in" aria-labelledby="sign-out-title">
        <h1 id="sign-out-title">Sign out of Eduverse?</h1>
        <p>Confirm to end this session. You can sign in again to return to your school.</p>
        <form action="/auth/logout" method="post">
          <button className="button" type="submit">Sign out</button>
        </form>
        <p><a href="/workspace" className="button secondary">Back to school workspaces</a></p>
      </section>
    </main>
  </div>;
}
