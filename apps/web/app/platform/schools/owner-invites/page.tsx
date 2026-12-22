import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { platformAccess } from '../../../../lib/platform-api';
import { EduverseMark } from '../../../mark';
import { RotateOwnerForm } from './form';

export const metadata: Metadata = { title: 'Replace pending owner code', robots: { index: false, follow: false } };

export default async function OwnerInvitations() {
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
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/platform/schools">Private school setup</Link></nav>
      <p className="eyebrow">Platform operations</p><h1>Replace a pending owner code</h1>
      <p className="lead">Issue a new code for a school that has not claimed its initial owner invitation. This does not transfer ownership or send an email.</p>
      <p><Link className="button secondary" href="/platform/schools/owner-invites/reviewed">Review an exact pending owner invitation before replacing</Link></p>
      <RotateOwnerForm />
    </main>
  </div>;
}
