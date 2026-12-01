import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {schoolIdSchema} from '../../../../../../../lib/contracts';
import {exactStaffCertificateView,staffCertificateActions} from '../../../../../../../lib/staff-certificate-api';
import {CERT_STATE_LABELS,canChangeCertificate,certOperation,certScope,certificatePath} from '../../../../../../../lib/staff-certificate-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {exactStudentCertificateAccess} from '../access';
import {CertificateTransitionForm} from '../forms';
import {CertificateSnapshot} from '../snapshot';

export const metadata:Metadata={title:'Exact staff certificate review',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ReviewCertificate({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string;certificateId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId,certificateId}=await params;
  const scope=certScope.safeParse({schoolId,studentId}),id=schoolIdSchema.safeParse(certificateId);
  if(!scope.success||!id.success)notFound();
  const path=scope.data;
  const {school,token,grants}=await exactStudentCertificateAccess(path);
  const certificate=await academicView(exactStaffCertificateView(token,path,id.data));
  // The authorized exact record is enough for terminal history; a withdrawn certificate cannot transition again.
  const eligibility=certificate.state==='WITHDRAWN'?null:await academicView(staffCertificateActions(token,path,id.data));
  const operation=eligibility?certOperation.options.find(item=>canChangeCertificate(certificate,item,grants,eligibility)):undefined;
  // This is only a list position, never an input to the exact certificate or actions reads.
  const listAfter=schoolIdSchema.safeParse((await searchParams).listAfter);
  const back=certificatePath(path,undefined,
    listAfter.success&&listAfter.data.toLowerCase()<certificate.id.toLowerCase()?listAfter.data:undefined);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Bonafide certificate review" caption="Exact private staff record">
    <p><a href={back}>Back to student certificates</a></p>
    <p className="lead">Private in-app metadata only. No signature, downloadable document, public link or external delivery is provided.</p>
    <section className={'panel '+styles.panel} aria-labelledby="exact-bonafide">
      <h2 id="exact-bonafide">Reference {certificate.reference}</h2>
      <p><strong>Status:</strong> {CERT_STATE_LABELS[certificate.state]}</p>
      <p>Review revision {certificate.revision}</p>
      <CertificateSnapshot value={certificate}/>
      {certificate.issuedOn&&<p>Issued <time dateTime={certificate.issuedOn}>{certificate.issuedOn}</time> (school local).</p>}
      <p>The reference and captured labels do not change during review, release, or withdrawal.</p>
    </section>
    {operation?<section className={'panel '+styles.panel} aria-labelledby="confirm-bonafide">
      <h2 id="confirm-bonafide">Review and confirm</h2>
      <CertificateTransitionForm key={operation+':'+certificate.revision} scope={path} certificate={certificate} operation={operation}/>
    </section>:<p>{certificate.state==='WITHDRAWN'?'This withdrawn record is final.':
      'No action is available for this account and revision. Approval and release require distinct staff accounts and the required grants.'}</p>}
  </HomeworkFrame>;
}
