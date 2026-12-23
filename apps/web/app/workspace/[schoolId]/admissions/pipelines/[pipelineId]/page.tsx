import Link from 'next/link';
import { notFound } from 'next/navigation';
import type { Metadata } from 'next';
import { pipeline } from '../../../../../../lib/admissions';
import { admissionStageAnchor, outcomeLabels } from '../../../../../../lib/admission-contracts';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { EduverseMark } from '../../../../../mark';
import { onAdmissionError, schoolForAdmissions } from '../../access';

export const metadata: Metadata = {title: 'Admission pipeline', robots: {index: false, follow: false}};

export default async function AdmissionPipelinePage({params, searchParams}: {
  params: Promise<{schoolId: string; pipelineId: string}>; searchParams: Promise<{caseListAfter?: string | string[]}>;
}) {
  const routing = await params;
  const id = schoolIdSchema.safeParse(routing.pipelineId);
  if (!id.success) notFound();
  const {token, school, url} = await schoolForAdmissions(routing.schoolId, true);
  const workflow = await pipeline(token, school.id, id.data).catch(onAdmissionError);
  const names = new Map(workflow.stages.map((stage) => [stage.key, stage.label]));
  const cursor = school.permissions.includes('admissions.read')
    ? schoolIdSchema.safeParse((await searchParams).caseListAfter) : null;
  const returnQueue = cursor?.success ? url + '?' + new URLSearchParams({after: cursor.data}) : url;
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
    </header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={returnQueue} prefetch={cursor?.success ? false : undefined}>Admissions</Link></nav>
      <p className="eyebrow">Admission pipeline</p><h1>{workflow.label}</h1>
      {school.permissions.includes('admissions.configure')&&<p><Link className="button secondary" href={url+'/pipelines/'+workflow.id+'/copy'}>Review copy as new pipeline</Link></p>}
      {school.permissions.includes('admissions.read')&&<p><a className="button secondary" href={url+'/pipelines/'+workflow.id+'/stage-summary'}>View recorded stage counts</a></p>}
      <div className="academic-layout">
        <section className="panel"><h2>Stages</h2><ol className="academic-list">{workflow.stages.map((item) => <li key={item.key} id={admissionStageAnchor(item.key)} tabIndex={-1}>
          <strong>{item.label}</strong><span>{item.entryPoint ? 'Entry stage' : outcomeLabels[item.outcome]}</span>
        </li>)}</ol></section>
        <section className="panel"><h2>Allowed transitions</h2><ul className="academic-list">{workflow.transitions.map((edge) => (
          <li key={edge.fromStage + ':' + edge.toStage}>{names.get(edge.fromStage)} → {names.get(edge.toStage)}</li>
        ))}</ul></section>
      </div>
    </main>
  </div>;
}
