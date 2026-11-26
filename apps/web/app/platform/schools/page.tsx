import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError } from '../../../lib/api';
import { sessionToken } from '../../../lib/auth';
import { platformAccess } from '../../../lib/platform-api';
import { EduverseMark } from '../../mark';
import { ProvisionSchoolForm } from './form';

export const metadata: Metadata = { title: 'Private school setup', robots: { index: false, follow: false } };

export default async function PlatformSchools() {
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  try { await platformAccess(token); }
  catch (error) {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && error.status === 403) notFound();
    throw error;
  }
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link></nav>
      <p className="eyebrow">Platform operations</p><h1>Private school setup</h1>
      <p className="lead">Create an unpublished school and a private invitation for its first owner. This tool does not grant you access to the school.</p>
      <nav className="workspace-tools" aria-label="Platform school tools">
        <Link className="button secondary" href="/platform/schools/owner-invites">Replace a pending owner code</Link>
      </nav>
      <ProvisionSchoolForm />
    </main>
  </div>;
}
