import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {IncompleteMaintenanceHistory,readStaffFacilityMaintenanceQueue} from '../../../../../../lib/staff-maintenance-api';
import {MAINTENANCE_KIND_LABELS,MAINTENANCE_PAGE,MAINTENANCE_STATE_LABELS,closedMaintenanceQueuePath,isTerminalMaintenanceState,nextMaintenanceStates,staffMaintenanceHome,staffMaintenancePath,staffMaintenanceQueueQuery,
  staffMaintenanceScope} from '../../../../../../lib/staff-maintenance-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import styles from '../../../homework/homework.module.css';
import {staffMaintenanceAccess} from '../../access';
import {MaintenanceTriageForm} from '../../form';

export const metadata:Metadata={title:'Exact facility maintenance queue',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function ExactFacilityMaintenanceQueue({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string;facilityId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,categoryId,facilityId}=await params;
  const input=staffMaintenanceScope.safeParse({school:schoolId,category:categoryId,facility:facilityId});
  const filter=staffMaintenanceQueueQuery.safeParse(await searchParams);
  if(!input.success||!filter.success)notFound();
  const scope=input.data,{after,view}=filter.data,closed=view==='closed';
  const {school,token,grants}=await staffMaintenanceAccess(scope.school);
  if((after||closed)&&!grants.canRead)notFound();
  const read=closed
    ? readStaffFacilityMaintenanceQueue(token,scope,after,true).catch((error:unknown)=>{
      if(error instanceof IncompleteMaintenanceHistory||error instanceof SyntaxError||error instanceof TypeError||
        (error instanceof DOMException&&error.name==='TimeoutError')||
        (error instanceof ApiError&&[502,503,504].includes(error.status)))return null;
      throw error;
    })
    : grants.canRead?readStaffFacilityMaintenanceQueue(token,scope,after):Promise.resolve([]);
  const data=await academicView(read);
  const page=data?.slice(0,MAINTENANCE_PAGE)??[];
  const rows=closed?page.filter(row=>isTerminalMaintenanceState(row.state)):page;
  const next=data&&data.length>MAINTENANCE_PAGE&&page.at(-1)?.id;
  const queuePath=(cursor?:string)=>closed?closedMaintenanceQueuePath(scope,cursor):staffMaintenancePath(scope,undefined,cursor);
  const format=new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',dateStyle:'medium',timeStyle:'short'});
  return <HomeworkFrame title={closed?'Recorded closed maintenance requests':grants.canRead?'Exact facility maintenance queue':'Known maintenance request'} caption="Private staff maintenance"
    schoolId={school.id} schoolName={school.displayName}>
    {closed&&<RevalidatePrivatePage />}
    <p><a href={staffMaintenanceHome(school.id)}>Choose another known facility</a></p>
    <p className={styles.instructions}>Facility reference: {scope.facility}.</p>
    {grants.canRead?<section className={'panel '+styles.panel} aria-label="Exact physical issue queue">
      <h2>{closed?'Closed requests on this page':'Maintenance reports for this facility'}</h2>
      <p>Reports describe physical issues only. No reporter names or contact information are shown.</p>
      <p><a className="button secondary" href={closed?staffMaintenancePath(scope,undefined,after):closedMaintenanceQueuePath(scope,after)}>
        {closed?'Show all requests on this page':'Show recorded closed requests on this page'}</a></p>
      {closed&&<p>This view shows recorded terminal states, not proof of work performed. It filters only the current queue page; other pages can contain closed requests.</p>}
      {data===null?<><p role="alert">This page could not be verified. No request status is shown.</p>
        <p><a href={queuePath(after)}>Recheck this exact page</a></p></>
        : rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id}>
          <h3><a href={staffMaintenancePath(scope,row.id)+
            (closed?'?'+new URLSearchParams({queueView:'closed',...(after?{queueAfter:after}:{})}):
            after&&nextMaintenanceStates(row.state).length===0?'?'+new URLSearchParams({queueAfter:after}):'')}>{row.summary}</a></h3>
          <p>{MAINTENANCE_KIND_LABELS[row.kind]} · {MAINTENANCE_STATE_LABELS[row.state]}</p>
          {closed&&<p>Last recorded change <time dateTime={row.changedAt}>{format.format(new Date(row.changedAt))}</time> UTC.</p>}
        </li>)}</ul>:<p>{closed?'No closed requests were returned on this page.':'No reports were found for this facility on this page.'}</p>}
      {data!==null&&(after||next)&&<nav className="pagination" aria-label="Exact facility maintenance pages">
        {after&&<a href={queuePath()}>First page</a>}
        {next&&<a href={queuePath(next)}>Next page</a>}
      </nav>}
    </section>:<section className={'panel '+styles.panel} aria-label="Known exact request only">
      <h2>Triage an already known request</h2>
      <p>You cannot read this queue or report details. Continue only with the exact request ID, current status and revision already provided for this facility.</p>
      <MaintenanceTriageForm scope={scope} review={null}/>
    </section>}
  </HomeworkFrame>;
}
