import Link from 'next/link';
import { notFound } from 'next/navigation';
import type { Metadata } from 'next';
import { CASE_PAGE, cases, pipelines, UnverifiedAdmissionQueue } from '../../../../lib/admissions';
import { admissionStageAnchor, outcomeLabels } from '../../../../lib/admission-contracts';
import { schoolIdSchema } from '../../../../lib/contracts';
import { EduverseMark } from '../../../mark';
import { onAdmissionError, schoolForAdmissions } from './access';
import { AdmissionIntakeForm } from './forms';

export const metadata: Metadata = {title: 'Admissions', robots: {index: false, follow: false}};

export default async function AdmissionsPage({params, searchParams}: {
  params: Promise<{schoolId: string}>; searchParams: Promise<{after?: string}>;
}) {
  const {school, token, url} = await schoolForAdmissions((await params).schoolId, true);
  const raw = (await searchParams).after;
  const cursor = raw === undefined ? null : schoolIdSchema.safeParse(raw);
  if (cursor && !cursor.success) notFound();
  const canRead = school.permissions.includes('admissions.read');
  const canIntake = canRead && school.permissions.includes('admissions.intake');
  const [workflows, rows] = await Promise.all([
    pipelines(token, school.id), canRead ? cases(token, school.id, cursor?.data ?? null).catch((error: unknown) => {
      if (error instanceof UnverifiedAdmissionQueue) return null;
      throw error;
    }) : [],
  ]).catch(onAdmissionError);
  const page = rows?.slice(0, CASE_PAGE) ?? [];
  const retryPage = cursor ? url + '?' + new URLSearchParams({after: cursor.data}) : url;
  const caseListReturn = canRead && cursor ? '?' + new URLSearchParams({caseListAfter: cursor.data}) : '';
  const pipelineNames = new Map(workflows.map(({id, label}) => [id, label]));

  return <div className="page-shell">
    <header className="masthead">
      <Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
    </header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link></nav>
      <p className="eyebrow">{school.displayName} · Staff operations</p>
      <h1>Admissions</h1>
      <p className="lead">{canRead ? 'Track cases from intake to a decision. An approved case becomes a student only when it is enrolled.' :
        'Configure the stages and outcomes for this school’s admissions process.'}</p>
      <div className="academic-layout">
        {canRead && <section className="panel" aria-labelledby="admission-cases">
          <h2 id="admission-cases">Admission cases</h2>
          {rows === null ? <>
            <p role="alert">Admission cases could not be checked on this page.</p>
            <a className="button secondary" href={retryPage}>Retry this case page</a>
          </> : page.length ? <div className="table-scroll academic-table" role="region" aria-label="Admission cases table" tabIndex={0}>
            <table><thead><tr><th scope="col">Reference</th><th scope="col">Applicant</th><th scope="col">Pipeline</th><th scope="col">Stage</th><th scope="col">Status</th></tr></thead>
              <tbody>{page.map((item) => {
                const pipelineLabel = pipelineNames.get(item.pipelineId);
                return <tr key={item.id}>
                  <td><Link href={url + '/' + item.id + caseListReturn}>{item.reference}</Link></td><td>{item.applicantName}</td>
                  <td>{pipelineLabel ? <Link prefetch={false} href={url + '/pipelines/' + item.pipelineId + caseListReturn + '#' + admissionStageAnchor(item.stageKey)}
                    aria-label={pipelineLabel + ' pipeline, stage: ' + item.stageLabel}>{pipelineLabel}</Link> : 'Pipeline not listed'}</td>
                  <td>{item.stageLabel}</td><td>{outcomeLabels[item.outcome]}</td>
                </tr>;
              })}</tbody>
            </table>
          </div> : <p>No admission cases are listed on this page.</p>}
          {rows !== null && (cursor || rows.length > CASE_PAGE) && <nav className="workspace-tools academic-pages" aria-label="Admission case pages">
            {cursor && <Link className="button secondary" href={url}>First case page</Link>}
            {rows.length > CASE_PAGE && <Link className="button secondary" href={url + '?' + new URLSearchParams({after: page.at(-1)!.id})}>Next case page</Link>}
          </nav>}
        </section>}
        {canIntake && workflows.length > 0 && <AdmissionIntakeForm school={school.id} pipelines={workflows} />}
      </div>
      <section className="panel" aria-labelledby="workflow-list">
        <h2 id="workflow-list">Admission pipelines</h2>
        {school.permissions.includes('admissions.configure') && <nav className="workspace-tools academic-pages" aria-label="Admission pipeline tools">
          <Link className="button secondary" href={url + '/pipelines/new'}>New pipeline</Link>
          <Link className="button secondary" href={url + '/forms'}>Admissions forms</Link>
        </nav>}
        {workflows.length ? <ul className="academic-list">{workflows.map((workflow) => <li key={workflow.id}>
          {/* A directory entry opens the definition without reusing a previously visited stage fragment. */}
          <a href={url + '/pipelines/' + workflow.id + caseListReturn}>{workflow.label}</a>
        </li>)}</ul> : <p>No admission pipelines have been configured for this school.</p>}
      </section>
    </main>
  </div>;
}
