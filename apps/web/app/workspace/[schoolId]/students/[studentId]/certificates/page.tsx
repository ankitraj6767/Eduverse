import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {listStaffCertificates} from '../../../../../../lib/staff-certificate-api';
import {CERT_PAGE,CERT_STATE_LABELS,certListFilter,certScope,certificatePath} from '../../../../../../lib/staff-certificate-contracts';
import {STUDENT_READ} from '../../../../../../lib/student-record-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactStudentCertificateAccess} from './access';
import {CertificateDraftForm} from './forms';

export const metadata:Metadata={title:'Student certificate workflow',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StudentCertificates({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const scope=certScope.safeParse(await params),filter=certListFilter.safeParse(await searchParams);
  if(!scope.success||!filter.success)notFound();
  const path=scope.data,{after}=filter.data;
  const {school,caps,grants,token}=await exactStudentCertificateAccess(path);
  const list=await academicView(listStaffCertificates(token,path,after));
  const rows=list.slice(0,CERT_PAGE),next=list.length>CERT_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Student certificate workflow" caption="Private Bonafide certificate metadata">
    <p className="lead">Review Bonafide certificate metadata for {caps.studentLabel} only. This is not a signed document, downloadable PDF or public verification service.</p>
    <p>Three distinct staff accounts must draft, approve and release the exact certificate. Nothing is sent outside Eduverse.</p>
    {school.permissions.includes(STUDENT_READ)&&<p><a href={'/workspace/'+path.schoolId+'/students/'+path.studentId}>Back to student record</a></p>}
    <div className={styles.layout+(grants.canDraft?' '+styles.columns:'')}>
      <section className={'panel '+styles.panel} aria-labelledby="private-certificate-records">
        <h2 id="private-certificate-records">Records for this exact student</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id}>
          <h3><a href={certificatePath(path,row.id)+(after?'?'+new URLSearchParams({listAfter:after}):'')}>{row.reference}</a></h3>
          <p>{CERT_STATE_LABELS[row.state]} · {row.academicYearLabel}</p>
        </li>)}</ul>:<p>No certificates on this page.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Certificate pages">
          {after&&<a href={certificatePath(path)}>First page</a>}
          {next&&<a href={certificatePath(path,undefined,next)}>Next page</a>}
        </nav>}
      </section>
      {grants.canDraft&&<section className={'panel '+styles.panel} aria-labelledby="draft-bonafide">
        <h2 id="draft-bonafide">Draft Bonafide certificate metadata</h2>
        {caps.eligibleYears.length?<CertificateDraftForm scope={path} caps={caps}/>:
          <p>No current academic-year placement is available for this student. A draft cannot be created.</p>}
      </section>}
    </div>
  </HomeworkFrame>;
}
