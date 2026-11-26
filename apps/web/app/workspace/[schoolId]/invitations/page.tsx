import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { EduverseMark } from '../../../mark';
import { InvitationForms } from './form';

export const metadata: Metadata = { title: 'School invitations', robots: { index: false, follow: false } };

export default async function InvitationPage({ params }: { params: Promise<{ schoolId: string }> }) {
  const schoolId = schoolIdSchema.safeParse((await params).schoolId);
  if (!schoolId.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const schools = await memberships(token).catch((error) => {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    throw error;
  });
  const school = schools.find(({id}) => id === schoolId.data);
  if (!school?.permissions.includes('schools.roles.manage')) notFound();

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
    </header>
    <main id="content" className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link></nav>
      <h1>School invitations</h1>
      <p className="lead">Invite a new member using their verified account email. Assign their permissions separately after they join.</p>
      <InvitationForms school={school.id} />
    </main>
  </div>;
}
