import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {exactStaffLeaveReview,IncompleteStaffLeaveReview} from '../../../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_STATES,canDecideStaffLeave,leaveAdminId,staffLeaveAdminPath,staffLeaveExactPath,type StaffLeaveReviewItem} from '../../../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {staffLeaveAdminAccess} from '../../access';
import {LeaveDecisionForm} from '../../forms';

export const metadata:Metadata={title:'Exact staff leave review',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function ExactStaffLeaveReview({params,searchParams}:{
  params:Promise<{schoolId:string;leaveId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,leaveId}=await params,id=leaveAdminId.safeParse(leaveId);
  if(!id.success)notFound();
  const search=await searchParams;
  // The query is only a presentation mode and queue return hint, never GET authority.
  if(search.view!==undefined&&search.view!=='recorded')notFound();
  const readback=search.view==='recorded';
  const {school,token}=await staffLeaveAdminAccess(schoolId,'canReview');
  const hint=leaveAdminId.safeParse(search.queueAfter);
  const queueAfter=hint.success&&hint.data<id.data?hint.data:undefined;
  const back=staffLeaveAdminPath(school.id,'review',undefined,queueAfter);
  let row:StaffLeaveReviewItem;
  try{row=await academicView(exactStaffLeaveReview(token,school.id,id.data));}
  catch(cause){
    if(!readback||!(cause instanceof IncompleteStaffLeaveReview))throw cause;
    return <HomeworkFrame title="Exact staff leave review" caption="Private staff request" schoolId={school.id} schoolName={school.displayName}>
      <p><a href={back}>Back to pending requests</a></p>
      <p role="status">The current state of this exact request could not be verified.</p>
      <p><a href={staffLeaveExactPath(school.id,id.data,queueAfter,readback)}>Retry this exact check</a></p>
    </HomeworkFrame>;
  }
  return <HomeworkFrame title="Exact staff leave review" caption="Private staff request" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={back}>Back to pending requests</a></p>
    {readback&&<p role="status">This check shows the current recorded state only. It does not confirm whether your earlier action caused it.</p>}
    <section className={'panel '+styles.panel} aria-label="Exact request details">
      <h2>{row.staffLabel} · {row.categoryLabel}</h2>
      <p><strong>Status:</strong> {LEAVE_ADMIN_STATES[row.state]} · Revision {row.revision}</p>
      <p><strong>Inclusive school-local dates:</strong> <time dateTime={row.startsOn}>{row.startsOn}</time> to <time dateTime={row.endsOn}>{row.endsOn}</time>.</p>
    </section>
    {readback?null:canDecideStaffLeave(row)?<section className={'panel '+styles.panel} aria-label="Review exact decision">
      <h2>Review and confirm</h2>
      <LeaveDecisionForm school={school.id} row={row} queueAfter={queueAfter} key={row.id+':'+row.revision}/>
    </section>:<p>No decision is available for this exact request and revision.</p>}
  </HomeworkFrame>;
}
