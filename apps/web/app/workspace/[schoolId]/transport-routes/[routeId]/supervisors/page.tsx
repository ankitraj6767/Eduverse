import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {staffTransportMode,transportId,transportStaffPath} from '../../../../../../lib/transport-staff-contracts';
import {activeRouteSupervisorGrants} from '../../../../../../lib/transport-supervisor-api';
import {canOpenTransportSupervisorGrants,transportSupervisorPath,transportSupervisorQuery} from '../../../../../../lib/transport-supervisor-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';

export const metadata:Metadata={title:'Route supervisor grants',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function RouteSupervisorGrants({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const selected=await params;
  const route=transportId.safeParse(selected.routeId);
  const query=transportSupervisorQuery.safeParse(await searchParams);
  if(!route.success||!query.success)notFound();
  const {school,token}=await signedSchool(selected.schoolId);
  if(!canOpenTransportSupervisorGrants(school.permissions))notFound();
  const {shown,next}=await academicView(activeRouteSupervisorGrants(token,school.id,route.data,query.data.after));
  const ordinaryRouteMode=staffTransportMode(school.permissions);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Route supervisor grants" caption="Transport access">
    {(ordinaryRouteMode==='read'||ordinaryRouteMode==='manage')&&
      <a className="text-link" href={transportStaffPath(school.id,route.data)}>Back to route plan</a>}
    <section className={'panel '+styles.panel} aria-labelledby="current-supervisor-grants">
      <h2 id="current-supervisor-grants">Active grants for this route</h2>
      <p>These are recorded route assignments. Each account must also retain its separate assigned-route permission to use it.</p>
      {shown.length?<ul className={styles.items}>{shown.map((grant)=><li className={styles.item} key={grant.id}>
        <bdi>Account identifier: {grant.subject}</bdi>
      </li>)}</ul>:<p>{query.data.after?'No more active grants on this page.':'No active supervisor grants are recorded for this route.'}</p>}
      {(query.data.after||next)&&<nav className="pagination" aria-label="Route supervisor grant pages">
        {query.data.after&&<a href={transportSupervisorPath(school.id,route.data)}>First page</a>}
        {next&&<a href={transportSupervisorPath(school.id,route.data,next)}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
