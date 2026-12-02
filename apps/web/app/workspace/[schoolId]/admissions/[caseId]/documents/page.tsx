import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import {
  ADMISSION_DOCUMENTS_MANAGE, DOCUMENT_STATUS_PAGE, UnverifiedAdmissionDocumentRegister,
  admissionDocumentRegister, documentRegisterPaths, documentRegisterQuery,
} from '../../../../../../lib/admission-document-register';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';
import { onAdmissionError, schoolForAdmissions } from '../../access';

export const metadata: Metadata = {title:'Case document status',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic = 'force-dynamic';

const labels = {
  PENDING:'Pending upload',
  SCANNING:'Awaiting scan result',
  CLEAN:'Scan reports clean',
  QUARANTINED:'Quarantined',
};

export default async function AdmissionDocumentRegisterPage({params, searchParams}: {
  params: Promise<{schoolId:string;caseId:string}>;
  searchParams: Promise<Record<string,string|string[]|undefined>>;
}) {
  const route=await params;
  const caseId=schoolIdSchema.safeParse(route.caseId);
  const query=documentRegisterQuery.safeParse(await searchParams);
  if (!caseId.success || !query.success) notFound();
  const {school,token}=await schoolForAdmissions(route.schoolId);
  if (!school.permissions.includes(ADMISSION_DOCUMENTS_MANAGE)) notFound();
  // The native listing independently checks both staff grants and the exact
  // case. It is not the separately gated synthetic blob-store capability.
  const result=await admissionDocumentRegister(token,school.id,caseId.data,query.data.after).catch((error:unknown)=>{
    if (error instanceof UnverifiedAdmissionDocumentRegister || error instanceof SyntaxError ||
        (error instanceof ApiError && [502,503,504].includes(error.status)) ||
        (error instanceof DOMException && error.name==='TimeoutError')) return null;
    return onAdmissionError(error);
  });
  const {casePath,documentPage}=documentRegisterPaths(school.id,caseId.data,query.data);
  const page=result?.slice(0,DOCUMENT_STATUS_PAGE)??[];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private admissions workspace" title="Case document status">
    <RevalidatePrivatePage />
    <p><a className="text-link" href={casePath}>Back to this admission case</a></p>
    <section className="panel" aria-labelledby="document-status-list">
      <h2 id="document-status-list">Upload and scan register</h2>
      <p>A clean scan does not mean an officer reviewed the document. This page does not show file contents,
        delivery, custody or an admission decision.</p>
      {result===null ? <>
        <p role="alert">The current page could not be verified. No document status is shown.</p>
        <p><a className="button secondary" href={documentPage(query.data.after)}>Check this document page again</a></p>
      </> : page.length ? <ul className="academic-list">{page.map(row=>
        <li key={row.id}><strong>{row.label}</strong><p>{labels[row.state]}</p></li>)}</ul>
      : <p>No document slots were returned on this page.</p>}
      {result && (query.data.after || result.length>DOCUMENT_STATUS_PAGE) &&
        <nav className="workspace-tools" aria-label="Document status pages">
          {query.data.after && <a href={documentPage()}>First page</a>}
          {result.length>DOCUMENT_STATUS_PAGE && <a href={documentPage(page.at(-1)!.id)}>Next page</a>}
        </nav>}
    </section>
  </HomeworkFrame>;
}
