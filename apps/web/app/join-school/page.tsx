import type { Metadata } from 'next';
import Link from 'next/link';
import { sessionToken } from '../../lib/auth';
import {joinSchoolQuery,schoolJoinSignInPath} from '../../lib/invitation-join-contracts';
import { EduverseMark } from '../mark';
import { JoinForm } from './form';

// Match the site policy: no cross-origin referrer, without suppressing the
// browser's Origin on the same-origin native sign-in form POST.
export const metadata: Metadata = { title: 'Join a school', robots: { index: false, follow: false }, referrer: 'same-origin' };

export default async function JoinSchoolPage({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}) {
  const query=joinSchoolQuery.safeParse(await searchParams);
  const school=query.data?.school;
  const access = await sessionToken();
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link></header>
    <main id="content" className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link></nav>
      <div className="panel sign-in">
        <h1>Join a school</h1>
        <p className="lead">Use the account with the verified email address your school invited.</p>
        {!query.success&&<p role="status">The school selection was not recognized. Enter the School ID provided by your school.</p>}
        {school&&<p>School ID selected: <strong>{school}</strong>. The separately shared invitation code is still required.
          {' '}<Link href="/join-school">Use a different school</Link></p>}
        {access && <JoinForm key={school??'manual'} selectedSchool={school}/>}
        <form action={schoolJoinSignInPath(school)} method="post">
          <button className={access ? 'button secondary' : 'button'} type="submit">
            {access ? 'Sign in again' : 'Sign in to use an invitation'}
          </button>
        </form>
      </div>
    </main>
  </div>;
}
