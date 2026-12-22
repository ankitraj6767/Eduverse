import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../../../../lib/api';
import { key } from '../../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import {
  ADMISSION_DOCUMENTS_MANAGE, UnverifiedAdmissionDocumentRegister,
  documentCustodyQuery, documentRegisterPaths, exactAdmissionDocumentCustodyEvidence,
  openDocumentCustodySelection,
} from '../../../../../../../lib/admission-document-register';
import { HomeworkFrame } from '../../../../homework/frame';
import { RevalidatePrivatePage } from '../../../../my-report-cards/print-controls';
import { onAdmissionError, schoolForAdmissions } from '../../../access';

export const metadata: Metadata={title:'Recorded document custody evidence',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

const recordedStateLabels={
  PENDING:'Pending upload',SCANNING:'Awaiting scan result',CLEAN:'Recorded clean state',QUARANTINED:'Recorded quarantined state',
};
const bindingLabels={UNBOUND:'No recorded binding',RECORDED:'Version binding recorded'};
const verdictLabels={
  NOT_BOUND:'No recorded binding to compare',
  NO_MATCHING_VERDICT:'No matching verdict record',
  CLEAN_ONLY:'Only matching clean verdict records',
  NON_CLEAN_PRESENT:'Matching non-clean verdict record present',
};
const metadataLabels={
  NOT_INSPECTED:'Synthetic metadata not inspected',
  MATCHING_VERSION:'Local synthetic metadata has a matching version',
  OTHER_VERSION:'Local synthetic metadata has another version',
  NO_LOCAL_RECORD:'No local synthetic metadata record',
};

export default async function AdmissionDocumentCustodyPage({params,searchParams}:{
  params:Promise<{schoolId:string;caseId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,caseId=schoolIdSchema.safeParse(route.caseId);
  const query=documentCustodyQuery.safeParse(await searchParams);
  if(!caseId.success||!query.success)notFound();
  const {school,token}=await schoolForAdmissions(route.schoolId);
  if(!school.permissions.includes('admissions.read')||!school.permissions.includes(ADMISSION_DOCUMENTS_MANAGE))notFound();
  const {after,selection}=query.data;
  const {documentPage,custodyPage}=documentRegisterPaths(school.id,caseId.data,query.data);
  const exact=await openDocumentCustodySelection(key(),token,school.id,caseId.data,selection);
  const evidence=exact?await exactAdmissionDocumentCustodyEvidence(token,school.id,caseId.data,exact).catch((error:unknown)=>{
    if(error instanceof UnverifiedAdmissionDocumentRegister||error instanceof TypeError||
      (error instanceof ApiError&&[429,502,503,504].includes(error.status))||
      (error instanceof DOMException&&(error.name==='TimeoutError'||error.name==='AbortError')))return null;
    return onAdmissionError(error);
  }):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private admissions workspace" title="Recorded document custody evidence">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={documentPage(exact?after:undefined)}>Back to the document status page</a></p>
    <section className="panel" aria-labelledby="custody-evidence">
      <h2 id="custody-evidence">Recorded custody evidence</h2>
      <p>These are stored metadata observations only. They do not attest to provider storage, retrievable bytes,
        a new scan, approval, or permission to open the document. No contents or identifiers are displayed.</p>
      {evidence?<dl>
        <dt>Recorded document state</dt><dd>{recordedStateLabels[evidence.recordedState]}</dd>
        <dt>Recorded binding</dt><dd>{bindingLabels[evidence.bindingEvidence]}</dd>
        <dt>Matching verdict evidence</dt><dd>{verdictLabels[evidence.matchingVerdictEvidence]}</dd>
        <dt>Synthetic metadata evidence</dt><dd>{metadataLabels[evidence.syntheticMetadataEvidence]}</dd>
      </dl>:<p role="alert">The selected document evidence could not be verified. No evidence is shown.</p>}
      {exact&&<p><a className="button secondary" href={custodyPage(after,selection)}>Check this evidence again</a></p>}
    </section>
  </HomeworkFrame>;
}
