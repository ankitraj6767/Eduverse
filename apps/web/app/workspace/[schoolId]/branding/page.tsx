import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, brandConfiguration, memberships } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { BRAND_PERMISSION, schoolIdSchema } from '../../../../lib/contracts';
import { EduverseMark } from '../../../mark';
import { BrandingForm } from './form';

export const metadata: Metadata = { title: 'Branding settings', robots: { index: false, follow: false } };

export default async function BrandingSettings({ params }: { params: Promise<{ schoolId: string }> }) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  if (!id.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const school = await memberships(token).then((schools) => schools.find(({ id: schoolId }) => id.data === schoolId)).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    throw error;
  });
  if (!school || !school.permissions.includes(BRAND_PERMISSION)) notFound();
  const brand = await brandConfiguration(token, id.data).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
    throw error;
  });
  if (brand.slug !== school.slug) notFound();
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link><span aria-hidden="true">/</span><Link href={'/workspace/' + id.data}>{brand.displayName}</Link></nav>
      <p className="eyebrow">School settings</p><h1>Branding settings</h1>
      <p className="lead">Manage how your school appears on Eduverse. Publishing controls whether anyone can open your public school page.</p>
      <p><Link href={'/workspace/' + id.data + '/branding/accent'}>Review a color-only accent change</Link></p>
      <BrandingForm schoolId={id.data} initial={brand} />
    </main>
  </div>;
}
