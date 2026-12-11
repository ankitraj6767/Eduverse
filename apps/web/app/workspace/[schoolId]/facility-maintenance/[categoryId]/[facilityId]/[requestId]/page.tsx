import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {IncompleteMaintenanceHistory,readExactStaffMaintenanceRequest} from '../../../../../../../lib/staff-maintenance-api';
import {MAINTENANCE_KIND_LABELS,MAINTENANCE_STATE_LABELS,closedMaintenanceQueuePath,exactMaintenanceReviewPath,isTerminalMaintenanceState,maintenanceId,maintenanceQueueReturnAfter,nextMaintenanceStates,staffMaintenancePath,staffMaintenanceScope}
  from '../../../../../../../lib/staff-maintenance-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import styles from '../../../../homework/homework.module.css';
import {staffMaintenanceAccess} from '../../../access';
import {MaintenanceTriageForm} from '../../../form';

export const metadata:Metadata={title:'Exact facility maintenance request',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function ExactStaffMaintenanceRequest({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string;facilityId:string;requestId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,categoryId,facilityId,requestId}=await params;
  const input=staffMaintenanceScope.safeParse({school:schoolId,category:categoryId,facility:facilityId}),id=maintenanceId.safeParse(requestId);
  if(!input.success||!id.success)notFound();
  const hints=await searchParams;
  if(hints.queueView!==undefined&&hints.queueView!=='closed')notFound();
  const closed=hints.queueView==='closed';
  const scope=input.data,{school,token,grants}=await staffMaintenanceAccess(scope.school,'canRead');
  // Validate only for navigation; neither this hint nor a filtered view authorizes a record.
  const queueAfter=maintenanceQueueReturnAfter(id.data,hints.queueAfter);
  const reloadUrl=exactMaintenanceReviewPath(scope,id.data,queueAfter);
  const row=await academicView(readExactStaffMaintenanceRequest(token,scope,id.data)).catch((cause:unknown)=>{
    if(!closed&&cause instanceof IncompleteMaintenanceHistory)return null;
    throw cause;
  });
  if(!row)return <HomeworkFrame title="Exact facility maintenance request" caption="Private physical issue"
    schoolId={school.id} schoolName={school.displayName}>
    <p role="alert">The exact request could not be verified. No request details are shown.</p>
    <a href={reloadUrl}>Recheck this exact request</a>
  </HomeworkFrame>;
  if(closed&&!isTerminalMaintenanceState(row.state))notFound();
  const format=new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',dateStyle:'medium',timeStyle:'short'});
  return <HomeworkFrame title="Exact facility maintenance request" caption="Private physical issue" schoolId={school.id} schoolName={school.displayName}>
    {closed&&<RevalidatePrivatePage />}
    <p><a href={closed?closedMaintenanceQueuePath(scope,queueAfter):staffMaintenancePath(scope,undefined,queueAfter)}>
      {closed?'Back to recorded closed requests':'Back to exact facility queue'}</a></p>
    <section className={'panel '+styles.panel} aria-label="Physical request details">
      <h2>{row.summary}</h2>
      <p>{MAINTENANCE_KIND_LABELS[row.kind]} · {MAINTENANCE_STATE_LABELS[row.state]} · Revision {row.revision}</p>
      <p className={styles.instructions}>Request reference: {row.id}.</p>
      <p>Reported <time dateTime={row.reportedAt}>{format.format(new Date(row.reportedAt))}</time> UTC. Last changed{' '}
        <time dateTime={row.changedAt}>{format.format(new Date(row.changedAt))}</time> UTC.</p>
    </section>
    {grants.canManage&&row.revision<3&&nextMaintenanceStates(row.state).length>0&&
      <section className={'panel '+styles.panel} aria-label="Review a maintenance state">
        <h2>Review and confirm a transition</h2>
        <MaintenanceTriageForm key={row.id+':'+row.revision} scope={scope} review={row} reloadUrl={reloadUrl}/>
      </section>}
  </HomeworkFrame>;
}
