import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {IncompleteStaffLeaveQueue,listStaffLeaveReview} from '../../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_PAGE,leaveAdminPageQuery,staffLeaveAdminPath} from '../../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffLeaveAdminAccess} from '../access';

export const metadata:Metadata={title:'Pending staff leave requests',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffLeaveReviewQueue({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=leaveAdminPageQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await staffLeaveAdminAccess((await params).schoolId,'canReview');
  const {after}=query.data;
  const all=await academicView(listStaffLeaveReview(token,school.id,after)).catch(cause=>{
    if(cause instanceof IncompleteStaffLeaveQueue)return null;
    throw cause;
  });
  if(all===null)return <HomeworkFrame title="Pending staff leave requests" caption="Private reviewer queue" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={staffLeaveAdminPath(school.id)}>Back to staff leave administration</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="incomplete-staff-leave-review">
      <h2 id="incomplete-staff-leave-review">Pending requests could not be verified</h2>
      <p>No request or count is shown until this page can be read completely.</p>
      <p><a className="button secondary" href={staffLeaveAdminPath(school.id,'review',undefined,after)}>Retry this page</a></p>
    </section>
  </HomeworkFrame>;
  const rows=all.slice(0,LEAVE_ADMIN_PAGE),next=all.length>LEAVE_ADMIN_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame title="Pending staff leave requests" caption="Private reviewer queue" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={staffLeaveAdminPath(school.id)}>Back to staff leave administration</a></p>
    <p className="lead">Only pending requests from other staff appear here. Dates are school local; there are no reasons or attachments.</p>
    <p><a className="button secondary" href={staffLeaveAdminPath(school.id,'review')+'/known'}>Open a known request</a></p>
    <section className={'panel '+styles.panel} aria-label="Pending requests from other staff">
      <h2>Requests awaiting review</h2>
      {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id}>
        <h3><a href={staffLeaveAdminPath(school.id,'review',row.id)+(after?'?'+new URLSearchParams({queueAfter:after}):'')}>
          {row.staffLabel} · {row.categoryLabel}</a></h3>
        <p><time dateTime={row.startsOn}>{row.startsOn}</time> to <time dateTime={row.endsOn}>{row.endsOn}</time></p>
      </li>)}</ul>:<p>No pending requests on this page.</p>}
      {(after||next)&&<nav className="pagination" aria-label="Staff leave review pages">
        {after&&<a href={staffLeaveAdminPath(school.id,'review')}>First page</a>}
        {next&&<a href={staffLeaveAdminPath(school.id,'review',undefined,next)}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
