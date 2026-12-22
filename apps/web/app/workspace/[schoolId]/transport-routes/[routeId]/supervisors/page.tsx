import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {key} from '../../../../../../lib/auth';
import {openTransportSupervisorReview,sealTransportSupervisorReview} from '../../../../../../lib/transport-supervisor-review';
import {RouteSupervisorRevokeForm} from './revoke-form';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {staffTransportMode,transportId,transportStaffPath} from '../../../../../../lib/transport-staff-contracts';
import {activeRouteSupervisorGrants} from '../../../../../../lib/transport-supervisor-api';
import {canOpenTransportSupervisorGrants,transportSupervisorPath,transportSupervisorQuery} from '../../../../../../lib/transport-supervisor-contracts';
import {canReadTransportSupervisorOperation} from '../../../../../../lib/transport-supervisor-issue';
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
  const {after,review:locator}=query.data;
  const secret=key();
  const choice=locator?await openTransportSupervisorReview(secret,token,locator,school.id,route.data,'locate'):null;
  const review=choice&&choice.after===after?shown.find(({id,subject})=>id===choice.grant&&subject===choice.subject):undefined;
  const context=(grant:(typeof shown)[number])=>({school:school.id,route:route.data,after,grant:grant.id,subject:grant.subject});
  const links=await Promise.all(shown.map((grant)=>sealTransportSupervisorReview(secret,token,context(grant),'locate')));
  const ticket=review?await sealTransportSupervisorReview(secret,token,context(review),'revoke'):null;
  const refresh=transportSupervisorPath(school.id,route.data,after);
  const ordinaryRouteMode=staffTransportMode(school.permissions);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Route supervisor grants" caption="Transport access">
    {(ordinaryRouteMode==='read'||ordinaryRouteMode==='manage')&&
      <a className="text-link" href={transportStaffPath(school.id,route.data)}>Back to route plan</a>}
    <section className={'panel '+styles.panel} aria-labelledby="current-supervisor-grants">
      <h2 id="current-supervisor-grants">Active grants for this route</h2>
      {canReadTransportSupervisorOperation(school.permissions)&&<p><a className="text-link" href={transportSupervisorPath(school.id,route.data)+'/issue'}>Review or check a supervisor issuance operation</a></p>}
      <p>These are recorded route assignments. Each account must also retain its separate assigned-route permission to use it.</p>
      {shown.length?<ul className={styles.items}>{shown.map((grant,index)=><li className={styles.item} key={grant.id}>
        <bdi>Account identifier: {grant.subject}</bdi>
        <a className="text-link" href={transportSupervisorPath(school.id,route.data,after,links[index])}
          aria-label={'Review revocation for account '+grant.subject}>Review revocation</a>
      </li>)}</ul>:<p>{query.data.after?'No more active grants on this page.':'No active supervisor grants are recorded for this route.'}</p>}
      {(query.data.after||next)&&<nav className="pagination" aria-label="Route supervisor grant pages">
        {query.data.after&&<a href={transportSupervisorPath(school.id,route.data)}>First page</a>}
        {next&&<a href={transportSupervisorPath(school.id,route.data,next)}>Next page</a>}
      </nav>}
    </section>
    {query.data.review&&<section className={'panel '+styles.panel} aria-labelledby="review-supervisor-revocation">
      <h2 id="review-supervisor-revocation">Review route grant revocation</h2>
      {review&&ticket?<><p>This removes only the selected route grant for <bdi>{review.subject}</bdi>. It does not remove the account’s role or its other route grants.</p>
        <RouteSupervisorRevokeForm key={locator} school={school.id} route={route.data} ticket={ticket}/></>:
        <p role="status">The selected grant is not available on this page.</p>}
      <a href={refresh} className="text-link">Return to current grants</a>
    </section>}
  </HomeworkFrame>;
}
