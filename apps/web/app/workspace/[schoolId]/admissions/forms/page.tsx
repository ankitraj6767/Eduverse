import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../../lib/api';
import { publishedForms } from '../../../../../lib/applicant-api';
import { pipelines } from '../../../../../lib/admissions';
import { managedForms } from '../../../../../lib/managed-admission-forms';
import { EduverseMark } from '../../../../mark';
import { onAdmissionError, schoolForAdmissions } from '../access';
import { FormEditor, PublicationControl } from './editor';
import { SavedApplicantPreview } from './applicant-preview';
import styles from './forms.module.css';

export const metadata: Metadata = { title: 'Admissions forms', robots: { index: false, follow: false } };

export default async function AdmissionFormsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams?: Promise<{ verifyPublic?: string | string[] }>;
}) {
  const { school, token, url } = await schoolForAdmissions((await params).schoolId, true);
  if (!school.permissions.includes('admissions.configure')) notFound();
  const [definitions, forms] = await Promise.all([pipelines(token, school.id), managedForms(token, school.id)]).catch(onAdmissionError);
  const verifyPublic = forms.length > 0 && (await searchParams)?.verifyPublic === '1';
  const publicFormKeys = verifyPublic ? await publishedForms(school.slug)
    .then((items) => new Set(items.map(({ formKey }) => formKey)))
    .catch((error: unknown) => {
      if ((error instanceof ApiError && (error.status === 401 || error.status === 403 || (error.status >= 500 && error.status <= 599))) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }) : null;
  const pipelineNames = new Map(definitions.map(({ id, label }) => [id, label]));
  const spokenTitle = (title: string) => title.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase();
  const titleCounts = new Map<string, number>();
  for (const { title } of forms) {
    const key = spokenTitle(title);
    titleCounts.set(key, (titleCounts.get(key) ?? 0) + 1);
  }

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button type="submit" className="button secondary">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={url}>Admissions</Link></nav>
      <p className="eyebrow">{school.displayName}</p><h1>Admissions forms</h1>
      <p className="lead">Define what applicants see and control when each form accepts applications. Both open intake and public school branding are required for a form to appear on the school website.</p>

      {definitions.length > 0 && <p><Link className="button secondary" href={url + '/forms/reviewed'}>Review a new closed form</Link></p>}
      {definitions.length ? <FormEditor schoolId={school.id} pipelines={definitions} /> :
        <section className={'panel ' + styles.panel}><h2>No admissions pipeline available</h2>
          <p className="hint">Create a <Link href={url + '/pipelines/new'}>pipeline</Link> before setting up a form.</p></section>}
      <section className={'attendance-roster ' + styles.panel} aria-labelledby="managed-forms">
        <h2 id="managed-forms">Configured forms</h2>
        {forms.length > 0 && <p className="hint">Use each applicant page link to share the exact form. New applications still require public school branding and open intake. Existing applicants can return to the same link and sign in with the account they used to apply.</p>}
        {forms.length > 0 && <form action={url + '/forms'} method="get" aria-label="Check public forms list">
          <input type="hidden" name="verifyPublic" value="1" />
          <button className="button secondary" type="submit">{verifyPublic ? 'Check public listing again' : 'Check public listing'}</button>
          <p className="hint">This checks the public forms list, not whether a direct link accepts new applications. Check again after changing intake or website settings.</p>
        </form>}
        {verifyPublic && !publicFormKeys && <p className="hint" role="status">The public forms list could not be verified. The configured intake controls have not changed.</p>}
        {forms.length ? <ul className={styles.fields}>{forms.map((item) => {
          // The title is display text; the canonical form key is unique within this school.
          const qualifiedTitle = (titleCounts.get(spokenTitle(item.title)) ?? 0) > 1 ? item.title + ' (form key ' + item.formKey + ')' : undefined;
          return <li key={item.id} className="panel">
            <h3>{item.title}</h3><p className="hint">Form key: <code>{item.formKey}</code> · Pipeline: {pipelineNames.get(item.pipelineId) ?? 'Not shown'}</p>
            {publicFormKeys && <p className="hint">Public list at time of check: <strong>
              {publicFormKeys.has(item.formKey) ? 'Listed' : 'Not listed'}
            </strong></p>}
            <details className={styles.status}><summary aria-label={qualifiedTitle && 'Review form definition for ' + qualifiedTitle}>Review form definition</summary>
              {item.guidance && <p className="hint">{item.guidance}</p>}
              {item.questions.length ? <ol className={styles.messages}>{item.questions.map((question) => <li key={question.key}>
                <strong>{question.label}</strong> {question.required ? '(required)' : '(optional)'}<ul className={styles.messages}>
                  {question.options.map((option) => <li key={option}>{option}</li>)}</ul>
              </li>)}</ol> : <p className="hint">No multiple-choice questions.</p>}
            </details>
            <SavedApplicantPreview item={item} qualifiedTitle={qualifiedTitle} />
            <p><a className="text-link" href={'/schools/' + school.slug + '/apply/' + item.formKey}
              referrerPolicy="no-referrer" aria-label={'Open applicant page for ' + (qualifiedTitle ?? item.title)}>Open applicant page</a></p>
            <PublicationControl schoolId={school.id} item={item} qualifiedTitle={qualifiedTitle} />
          </li>;
        })}</ul> : <p className="hint">No forms have been configured.</p>}
      </section>
    </main>
  </div>;
}
