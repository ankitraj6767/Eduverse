import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ApiError} from '../../../../../../../../lib/api';
import {academicView} from '../../../../../../../../lib/academic-view';
import {matchesReviewedStudent} from '../../../../../../../../lib/hostel-allocation-staff-contracts';
import {transferCurrent} from '../../../../../../../../lib/hostel-transfer-api';
import {hostelTransferCheckPath,hostelTransferCheckQuery,observedHostelTransferSource} from '../../../../../../../../lib/hostel-transfer-contracts';
import {HomeworkFrame} from '../../../../../homework/frame';
import styles from '../../../../../homework/homework.module.css';
import {exactTransferAccess} from '../access';

export const metadata:Metadata={title:'Check current hostel allocation after transfer',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const descriptions={
  source:'The original reviewed allocation is still active.',
  destination:'The student is currently assigned to the reviewed destination bed.',
  different:'A different allocation is currently active.',
  unknown:'The current allocation could not be verified.',
};
export default async function CheckHostelTransfer({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params;
  const selected=hostelTransferCheckQuery.safeParse(await searchParams);
  if(!selected.success)notFound();
  const {school,student,token,base}=await exactTransferAccess(schoolId,studentId);
  const observed=await academicView(transferCurrent(token,school.id,student.id).catch(error=>{
    if(error instanceof ApiError&&[401,403].includes(error.status))throw error;
    return null;
  }));
  const fresh=await exactTransferAccess(schoolId,studentId);
  if(fresh.token!==token||!matchesReviewedStudent(student,fresh.student))notFound();
  const state=observedHostelTransferSource(selected.data,observed);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Check current hostel allocation after transfer" caption="Private staff boarding">
    <p><a className="text-link" href={base}>Back to current allocation</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="hostel-transfer-check">
      <h2 id="hostel-transfer-check">{student.displayName} ({student.studentNumber})</h2>
      <p role="status">{descriptions[state]}</p>
      {observed&&<p>{observed.buildingLabel} · {observed.roomLabel} · {observed.bedCode}</p>}
      {state==='unknown'&&<a href={hostelTransferCheckPath(school.id,student.id,selected.data)}>Check the current allocation again</a>}
      <p className="hint">This shows what is recorded now. It does not prove that an earlier request changed the assignment. No transfer was resent.</p>
    </section>
  </HomeworkFrame>;
}
