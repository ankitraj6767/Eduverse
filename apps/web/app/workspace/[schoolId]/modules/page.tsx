import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { moduleSettings } from '../../../../lib/school-modules';
import { schoolModuleLabel } from '../../../../lib/school-module-contracts';
import { EduverseMark } from '../../../mark';
import { ModuleForm } from './form';

export const metadata: Metadata = { title: 'School modules', robots: { index: false, follow: false } };
function unauthorized(error: unknown): never {
  if (error instanceof ApiError && error.status === 401) redirect('/workspace');
  if (error instanceof ApiError && error.status === 403) notFound();
  throw error;
}

export default async function SchoolModulesPage({ params }: {params: Promise<{schoolId: string}>}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  if (!id.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const schools = await memberships(token).catch(unauthorized);
  const school = schools.find((entry) => entry.id === id.data);
  if (!school?.permissions.includes('schools.modules.manage')) notFound();
  const available = await moduleSettings(token, school.id).catch((error: unknown) => {
    if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    return unauthorized(error);
  });
  const settingsPath = '/workspace/' + school.id + '/modules';

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link></nav>
      <h1>School modules</h1>
      <p className="lead">Choose which optional features are available to this school. Access still depends on each member’s permissions.</p>
      <p><a className="button secondary" href={settingsPath + '/overview'}>Check module settings</a></p>
      {available === null ? <section className="panel" aria-labelledby="module-editor-unavailable-heading">
        <h2 id="module-editor-unavailable-heading">Module settings unavailable</h2>
        <p id="module-editor-unavailable" role="alert">We couldn’t verify the current school module settings. Reload before making changes.</p>
        <a className="button secondary" aria-describedby="module-editor-unavailable" href={settingsPath}>Reload settings</a>
      </section> : available.length ? <div className="academic-layout">{available.map((item) => (
        <ModuleForm key={item.key} school={school.id} module={item} label={schoolModuleLabel(item.key)} />))}
      </div> : <p>No optional modules are available yet.</p>}
    </main>
  </div>;
}
