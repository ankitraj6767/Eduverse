import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EduverseMark } from '../../../../../mark';
import { schoolForAdmissions } from '../../access';
import { PipelineBuilder } from './form';
import styles from './builder.module.css';

export const metadata: Metadata = { title: 'New admissions pipeline', robots: { index: false, follow: false } };

export default async function NewPipeline({ params }: { params: Promise<{ schoolId: string }> }) {
  const { school, url } = await schoolForAdmissions((await params).schoolId, true);
  if (!school.permissions.includes('admissions.configure')) notFound();
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button type="submit" className="button secondary">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={url}>Admissions</Link></nav>
      <p className="eyebrow">{school.displayName}</p><h1>New admissions pipeline</h1>
      <p className="lead">Define the stages an application can move through and review them before publishing. Published pipelines cannot be edited.</p>
      <div className={styles.shell}><PipelineBuilder schoolId={school.id} /></div>
    </main>
  </div>;
}
