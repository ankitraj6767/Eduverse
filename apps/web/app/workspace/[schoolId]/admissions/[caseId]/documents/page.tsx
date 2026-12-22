import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../../../lib/api';
import { key } from '../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import {
  ADMISSION_DOCUMENTS_MANAGE, DOCUMENT_STATUS_PAGE, UnverifiedAdmissionDocumentRegister,
  admissionDocumentRegister, documentRegisterPaths, documentRegisterQuery, exactAdmissionDocumentStatus,
  openDocumentStatusSelection, sealDocumentStatusSelection, sealDocumentCustodySelection,
} from '../../../../../../lib/admission-document-register';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';
import { onAdmissionError, schoolForAdmissions } from '../../access';

export const metadata: Metadata = {title:'Case document status',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic = 'force-dynamic';
const slotNameSuffix = (ordinal:number) => ', slot '+ordinal+' on this page';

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
  const {after,slot}=query.data;
  const recover=(error:unknown)=>{
    // A failed JSON GET cannot establish an empty page or a clean slot.
    if (error instanceof TypeError) return null;
    if (error instanceof UnverifiedAdmissionDocumentRegister || error instanceof SyntaxError ||
        (error instanceof ApiError && [429,502,503,504].includes(error.status)) ||
        (error instanceof DOMException && (error.name==='TimeoutError' || error.name==='AbortError'))) return null;
    return onAdmissionError(error);
  };
  const {caseReturnPath,documentPage,custodyPage}=documentRegisterPaths(school.id,caseId.data,query.data);
  const selection=slot ? await openDocumentStatusSelection(key(),token,school.id,caseId.data,slot) : null;
  const exact=selection ? await exactAdmissionDocumentStatus(token,school.id,caseId.data,selection).catch(recover) : null;
  const result=slot ? null : await admissionDocumentRegister(token,school.id,caseId.data,after).catch(recover);
  // Only a deliberately opened, exact verified status gets a separate
  // opaque custody selection. Neither the list nor a failed status probes it.
  const custodySelection=exact ? await sealDocumentCustodySelection(key(),token,school.id,caseId.data,exact.id) : null;
  // Return only an ordinary page position from a verified read, never the slot selection.
  const casePath=caseReturnPath(result!==null || exact ? after : undefined);
  const page=result?.slice(0,DOCUMENT_STATUS_PAGE)??[];
  const selectionKey=page.length ? key() : null;
  // These display ordinals do not affect the sealed exact-slot selection.
  const labelKeys=page.map(({label})=>label.normalize('NFC').trim().replace(/\s+/gu,' ').toLowerCase());
  const labelCounts=new Map<string,number>();
  for (const labelKey of labelKeys) labelCounts.set(labelKey,(labelCounts.get(labelKey)??0)+1);
  const repeated=labelKeys.map(labelKey=>(labelCounts.get(labelKey)??0)>1);
  const proposedNames=labelKeys.map((labelKey,index)=>labelKey+(repeated[index]?slotNameSuffix(index+1):''));
  // An authored label may already end with a generated suffix. If so, end
  // every action name with its unique page ordinal so the names cannot collide.
  const numberWholePage=new Set(proposedNames).size<proposedNames.length;
  const links=selectionKey ? await Promise.all(page.map(async (row,index) => ({row,
    ordinal:numberWholePage||repeated[index] ? index+1 : null,
    ticket:await sealDocumentStatusSelection(selectionKey,token,school.id,caseId.data,row.id)}))) : [];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private admissions workspace" title="Case document status">
    <RevalidatePrivatePage />
    <p><a className="text-link" href={casePath}>Back to this admission case</a></p>
    <section className="panel" aria-labelledby="document-status-list">
      <h2 id="document-status-list">Upload and scan register</h2>
      <p>A clean scan does not mean an officer reviewed the document. This page does not show file contents,
        delivery, custody or an admission decision.</p>
      {slot ? <>
        <h3>Recorded upload and scan status</h3>
        {exact ? <p><strong>{exact.label}</strong>: {labels[exact.state]}</p>
          : <p role="alert">The selected document slot could not be verified. No status is shown.</p>}
        {custodySelection&&<p><a className="text-link" href={custodyPage(after,custodySelection)}>
          Inspect recorded custody evidence</a></p>}
        <p>{selection && <><a className="button secondary" href={documentPage(after,slot)}>Check this slot again</a>{' '}</>}
          <a className={selection ? 'text-link' : 'button secondary'} href={documentPage(after)}>Back to the document status page</a></p>
      </> : result===null ? <>
        <p role="alert">The current page could not be verified. No document status is shown.</p>
        <p><a className="button secondary" href={documentPage(query.data.after)}>Check this document page again</a></p>
      </> : page.length ? <ul className="academic-list">{links.map(({row,ticket,ordinal})=>
        <li key={row.id}><strong>{row.label}</strong>
          {ordinal!==null && <span className="hint"> · Slot {ordinal} on this page</span>}
          <p>{labels[row.state]}</p>
          <a className="text-link" href={documentPage(after,ticket)}
            aria-label={'Check current status for ' + row.label + (ordinal===null ? '' : slotNameSuffix(ordinal))}>
            Check current status</a></li>)}</ul>
      : <p>No document slots were returned on this page.</p>}
      {result && (query.data.after || result.length>DOCUMENT_STATUS_PAGE) &&
        <nav className="workspace-tools" aria-label="Document status pages">
          {query.data.after && <a href={documentPage()}>First page</a>}
          {result.length>DOCUMENT_STATUS_PAGE && <a href={documentPage(page.at(-1)!.id)}>Next page</a>}
        </nav>}
    </section>
  </HomeworkFrame>;
}
