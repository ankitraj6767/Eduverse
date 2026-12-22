import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../../lib/api';
import {canIssueTransportSupervisor,canReadTransportSupervisorOperation,issueCanonicalId} from '../../../../../../../lib/transport-supervisor-issue';
import {readPublishedIssueRoute,verifySupervisorIssueScope,currentIssueSchool} from '../../../../../../../lib/transport-supervisor-issue-api';
import {transportSupervisorPath} from '../../../../../../../lib/transport-supervisor-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import styles from '../../../../homework/homework.module.css';
import {KnownIssueReceiptForm,SupervisorIssueForm} from './form';

export const metadata:Metadata={title:'Reviewed route supervisor grant',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

export default async function IssueRouteSupervisor({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const chosen=await params,route=issueCanonicalId.safeParse(chosen.routeId);
  if(!issueCanonicalId.safeParse(chosen.schoolId).success||!route.success||Object.keys(await searchParams).length!==0)notFound();
  const {school,token}=await currentIssueSchool(chosen.schoolId);
  if(!canReadTransportSupervisorOperation(school.permissions))notFound();
  const mayIssue=canIssueTransportSupervisor(school.permissions);
  // Receipt-only manager access must never require route metadata or grant-list discovery.
  // A current ordinary route reader may attempt the separate new-issue proof.
  let detail=mayIssue?await (async()=>{
    await verifySupervisorIssueScope(token,school.id,route.data);
    return readPublishedIssueRoute(token,school.id,route.data);
  })().catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    // Known exact receipt GET checks current manager and original issuer;
    // loss of route read or readback failure does not imply receipt denial.
    return null;
  }):null;
  if(mayIssue){
    const fresh=await currentIssueSchool(school.id);
    if(fresh.token!==token||fresh.school.id!==school.id||!canReadTransportSupervisorOperation(fresh.school.permissions))notFound();
    if(!canIssueTransportSupervisor(fresh.school.permissions))detail=null;
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Reviewed route supervisor grant" caption="Transport access">
    <RevalidatePrivatePage/>
    {detail&&<a className="text-link" href={transportSupervisorPath(school.id,route.data)}>Return to current grants</a>}
    <section className={'panel '+styles.panel} aria-labelledby="known-supervisor">
      <h2 id="known-supervisor">{detail?<>Published route: <bdi>{detail.label}</bdi> ({detail.code})</>:'New issuance unavailable'}</h2>
      {detail?<SupervisorIssueForm key={school.id+':'+route.data} school={school.id} route={route.data}/>:
        <p role="status">A current published route could not be verified. No new grant can be reviewed here.</p>}
    </section>
    <div className={'panel '+styles.panel}><KnownIssueReceiptForm key={school.id+':'+route.data} school={school.id} route={route.data}/></div>
  </HomeworkFrame>;
}
