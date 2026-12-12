import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {admissionPlacementReturnPath} from '../../../../../../lib/academic-placement-entry';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {
  IncompleteAdmissionCertificateEvidence,admissionCertificateQuery,admissionCertificateReferences,
  admissionCertificateReviewPath,canReviewAdmissionCertificates,currentAdmissionCertificateAccess,
  currentAdmissionCertificateStudent,openAdmissionCertificateReview,sealAdmissionCertificateReview,
} from '../../../../../../lib/admission-certificate-review';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {CERT_STATE_LABELS} from '../../../../../../lib/staff-certificate-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {onAdmissionError,schoolForAdmissions} from '../../access';

export const metadata:Metadata={title:'Admission Bonafide certificate review',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function recover(error:unknown){
  if(error instanceof IncompleteAdmissionCertificateEvidence||
    (error instanceof ApiError&&[502,503,504].includes(error.status))||
    (error instanceof DOMException&&error.name==='TimeoutError'))return null;
  return onAdmissionError(error);
}

export default async function AdmissionCertificateReview({params,searchParams}:{
  params:Promise<{schoolId:string;caseId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,caseId=schoolIdSchema.safeParse(route.caseId);
  const query=admissionCertificateQuery.safeParse(await searchParams);
  if(!caseId.success||!query.success)notFound();
  const {token,school}=await schoolForAdmissions(route.schoolId);
  if(!canReviewAdmissionCertificates(school.permissions))notFound();
  const scope=await openAdmissionCertificateReview(key(),token,school.id,caseId.data,query.data.selection);
  if(!scope)notFound();
  const here=admissionCertificateReviewPath(school.id,caseId.data,query.data.selection);
  const back=admissionPlacementReturnPath(school.id,scope.source);
  const page=await (async()=>{
    if(!await currentAdmissionCertificateStudent(token,scope)||
      !await currentAdmissionCertificateAccess(token,scope,school.permissions))notFound();
    const rows=await admissionCertificateReferences(token,scope);
    // Current independently authorized membership and the exact case and
    // learner are rechecked before rendering any row from the earlier list.
    const fresh=await schoolForAdmissions(school.id);
    if(fresh.token!==token||!canReviewAdmissionCertificates(fresh.school.permissions)||
      !await currentAdmissionCertificateStudent(token,scope)||
      !await currentAdmissionCertificateAccess(token,scope,fresh.school.permissions))notFound();
    return rows;
  })().catch(recover);
  const link=async(after?:string)=>admissionCertificateReviewPath(school.id,caseId.data,
    await sealAdmissionCertificateReview(key(),token,{...scope,after}));
  const first=page&&scope.after?await link():null;
  const next=page?.next?await link(page.next):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private admissions and certificate workspace" title="Admission Bonafide certificate review">
    <RevalidatePrivatePage/>
    <p><a href={back} referrerPolicy="no-referrer">Back to this admission case</a></p>
    <section className="panel" aria-labelledby="admission-bonafide-records">
      <h2 id="admission-bonafide-records">Bonafide references and recorded status</h2>
      <p>This review does not create, approve or release a certificate. No signed document or download is provided.</p>
      {!page?<>
        <p role="status">The exact enrollment or certificate records could not be verified. No references or states are shown.</p>
        <p><a href={here} referrerPolicy="no-referrer">Check this same certificate page again</a></p>
      </>:page.rows.length?<ul className="academic-list">{page.rows.map(({reference,state},index)=>
        <li key={index}><strong>{reference}</strong> · {CERT_STATE_LABELS[state]}</li>)}</ul>:
        <p>No Bonafide records are listed on this page.</p>}
      {(first||next)&&<nav aria-label="Certificate pages" className="workspace-tools">
        {first&&<a href={first} referrerPolicy="no-referrer">First certificate page</a>}
        {next&&<a href={next} referrerPolicy="no-referrer">Next certificate page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
