import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {exactStaffLeaveReview} from '../../../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_STATES,canDecideStaffLeave,leaveAdminId,staffLeaveAdminPath} from '../../../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {staffLeaveAdminAccess} from '../../access';
import {LeaveDecisionForm} from '../../forms';

export const metadata:Metadata={title:'Exact staff leave review',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactStaffLeaveReview({params,searchParams}:{
  params:Promise<{schoolId:string;leaveId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,leaveId}=await params,id=leaveAdminId.safeParse(leaveId);
  if(!id.success)notFound();
  const {school,token}=await staffLeaveAdminAccess(schoolId,'canReview');
  const row=await academicView(exactStaffLeaveReview(token,school.id,id.data));
  // A queue cursor is only a return hint. An exact request is always read unpaged.
  const hint=leaveAdminId.safeParse((await searchParams).queueAfter);
  const queueAfter=hint.success&&hint.data<row.id?hint.data:undefined;
  return <HomeworkFrame title="Exact staff leave review" caption="Private staff request" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={staffLeaveAdminPath(school.id,'review',undefined,queueAfter)}>Back to pending requests</a></p>
    <section className={'panel '+styles.panel} aria-label="Exact request details">
      <h2>{row.staffLabel} · {row.categoryLabel}</h2>
      <p><strong>Status:</strong> {LEAVE_ADMIN_STATES[row.state]} · Revision {row.revision}</p>
      <p><strong>Inclusive school-local dates:</strong> <time dateTime={row.startsOn}>{row.startsOn}</time> to <time dateTime={row.endsOn}>{row.endsOn}</time>.</p>
    </section>
    {canDecideStaffLeave(row)?<section className={'panel '+styles.panel} aria-label="Review exact decision">
      <h2>Review and confirm</h2>
      <LeaveDecisionForm school={school.id} row={row} key={row.id+':'+row.revision}/>
    </section>:<p>No decision is available for this exact request and revision.</p>}
  </HomeworkFrame>;
}
