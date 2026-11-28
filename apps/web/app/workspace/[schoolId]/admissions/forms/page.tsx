import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { pipelines } from '../../../../../lib/admissions';
import { managedForms } from '../../../../../lib/managed-admission-forms';
import { EduverseMark } from '../../../../mark';
import { onAdmissionError, schoolForAdmissions } from '../access';
import { FormEditor, PublicationControl } from './editor';
import styles from './forms.module.css';

export const metadata: Metadata = { title: 'Admissions forms', robots: { index: false, follow: false } };

export default async function AdmissionFormsPage({ params }: { params: Promise<{ schoolId: string }> }) {
  const { school, token, url } = await schoolForAdmissions((await params).schoolId, true);
  if (!school.permissions.includes('admissions.configure')) notFound();
  const [definitions, forms] = await Promise.all([pipelines(token, school.id), managedForms(token, school.id)]).catch(onAdmissionError);
  const pipelineNames = new Map(definitions.map(({ id, label }) => [id, label]));

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button type="submit" className="button secondary">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={url}>Admissions</Link></nav>
      <p className="eyebrow">{school.displayName}</p><h1>Admissions forms</h1>
      <p className="lead">Define what applicants see and control when each form accepts applications. Both open intake and public school branding are required for a form to appear on the school website.</p>

      {definitions.length ? <FormEditor schoolId={school.id} pipelines={definitions} /> :
        <section className={'panel ' + styles.panel}><h2>No admissions pipeline available</h2>
          <p className="hint">Create a <Link href={url + '/pipelines/new'}>pipeline</Link> before setting up a form.</p></section>}
      <section className={'attendance-roster ' + styles.panel} aria-labelledby="managed-forms">
        <h2 id="managed-forms">Configured forms</h2>
        {forms.length > 0 && <p className="hint">Use each applicant page link to share the exact form. New applications still require public school branding and open intake. Existing applicants can return to the same link and sign in with the account they used to apply.</p>}
        {forms.length ? <ul className={styles.fields}>{forms.map((item) => <li key={item.id} className="panel">
          <h3>{item.title}</h3><p className="hint">Form key: <code>{item.formKey}</code> · Pipeline: {pipelineNames.get(item.pipelineId) ?? 'Not shown'}</p>
          <details className={styles.status}><summary>Review form definition</summary>
            {item.guidance && <p className="hint">{item.guidance}</p>}
            {item.questions.length ? <ol className={styles.messages}>{item.questions.map((question) => <li key={question.key}>
              <strong>{question.label}</strong> {question.required ? '(required)' : '(optional)'}<ul className={styles.messages}>
                {question.options.map((option) => <li key={option}>{option}</li>)}</ul>
            </li>)}</ol> : <p className="hint">No multiple-choice questions.</p>}
          </details>
          <p><a className="text-link" href={'/schools/' + school.slug + '/apply/' + item.formKey}
            referrerPolicy="no-referrer" aria-label={'Open applicant page for ' + item.title}>Open applicant page</a></p>
          <PublicationControl schoolId={school.id} item={item} />
        </li>)}</ul> : <p className="hint">No forms have been configured.</p>}
      </section>
    </main>
  </div>;
}
