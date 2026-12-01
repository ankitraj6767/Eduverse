import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {readStaffFacilityMaintenanceQueue} from '../../../../../../lib/staff-maintenance-api';
import {MAINTENANCE_KIND_LABELS,MAINTENANCE_PAGE,MAINTENANCE_STATE_LABELS,nextMaintenanceStates,staffMaintenanceHome,staffMaintenancePath,staffMaintenanceQueueQuery,
  staffMaintenanceScope} from '../../../../../../lib/staff-maintenance-contracts';
import {HomeworkFrame} from '../../../homework/frame';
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
  const scope=input.data,{after}=filter.data;
  const {school,token,grants}=await staffMaintenanceAccess(scope.school);
  if(after&&!grants.canRead)notFound();
  const data=grants.canRead?await academicView(readStaffFacilityMaintenanceQueue(token,scope,after)):[];
  const rows=data.slice(0,MAINTENANCE_PAGE),next=data.length>MAINTENANCE_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame title={grants.canRead?'Exact facility maintenance queue':'Known maintenance request'} caption="Private staff maintenance"
    schoolId={school.id} schoolName={school.displayName}>
    <p><a href={staffMaintenanceHome(school.id)}>Choose another known facility</a></p>
    <p className={styles.instructions}>Facility reference: {scope.facility}.</p>
    {grants.canRead?<section className={'panel '+styles.panel} aria-label="Exact physical issue queue">
      <h2>Maintenance reports for this facility</h2>
      <p>Reports describe physical issues only. No reporter names or contact information are shown.</p>
      {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id}>
        <h3><a href={staffMaintenancePath(scope,row.id)+
          (after&&nextMaintenanceStates(row.state).length===0?'?'+new URLSearchParams({queueAfter:after}):'')}>{row.summary}</a></h3>
        <p>{MAINTENANCE_KIND_LABELS[row.kind]} · {MAINTENANCE_STATE_LABELS[row.state]}</p>
      </li>)}</ul>:<p>No reports were found for this facility on this page.</p>}
      {(after||next)&&<nav className="pagination" aria-label="Exact facility maintenance pages">
        {after&&<a href={staffMaintenancePath(scope)}>First page</a>}
        {next&&<a href={staffMaintenancePath(scope,undefined,next)}>Next page</a>}
      </nav>}
    </section>:<section className={'panel '+styles.panel} aria-label="Known exact request only">
      <h2>Triage an already known request</h2>
      <p>You cannot read this queue or report details. Continue only with the exact request ID, current status and revision already provided for this facility.</p>
      <MaintenanceTriageForm scope={scope} review={null}/>
    </section>}
  </HomeworkFrame>;
}
