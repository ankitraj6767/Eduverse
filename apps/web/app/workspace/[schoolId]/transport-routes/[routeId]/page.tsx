import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {mayOpenRouteServiceDay,routeServiceDayPath} from '../../../../../lib/transport-service-day-api';
import {staffTransportDetail} from '../../../../../lib/transport-staff-api';
import {nextTransportState,transportDetailQuery,transportId,transportStaffReadPath,TRANSPORT_STOP_LIMIT} from '../../../../../lib/transport-staff-contracts';
import {canOpenTransportSupervisorGrants,transportSupervisorPath} from '../../../../../lib/transport-supervisor-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {transportStaffAccess} from '../access';
import {DraftRouteEditor,RoutePublicationForm} from '../forms';

export const metadata:Metadata={title:'Exact transport route',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function TransportRouteDetail({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const routeParams=await params;
  const id=transportId.safeParse(routeParams.routeId);
  const raw=await searchParams;
  const query=transportDetailQuery.safeParse(raw);
  if(!id.success||!query.success)notFound();
  const {school,token,canManage,scope,timezone,base}=await transportStaffAccess(routeParams.schoolId,false,query.data.assignedOnly==='true');
  const detail=await academicView(staffTransportDetail(token,school.id,id.data,scope));
  if(!canManage&&detail.route.state!=='PUBLISHED')notFound();
  const {route,stops}=detail;
  const after=transportId.safeParse(raw.after);
  // Only an earlier ID can be the source cursor of this assigned route.
  const back=scope==='assigned'&&after.success&&after.data<route.id
    ?transportStaffReadPath(school.id,scope,undefined,after.data):base;
  const mayEdit=canManage&&route.state==='DRAFT';
  const target=nextTransportState(detail);
  const editor={school:school.id,route:route.id,revision:route.revision};
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={route.label} caption="Staff transport route">
    <a href={back} className="text-link">Back to transport routes</a>
    {canOpenTransportSupervisorGrants(school.permissions,scope)&&
      <p><a href={transportSupervisorPath(school.id,route.id)} className="text-link">View route supervisor grants</a></p>}
    {route.state==='PUBLISHED'&&mayOpenRouteServiceDay(school.permissions,scope)&&
      <p><a className="button secondary" href={routeServiceDayPath(school.id,route.id,scope)}>Check this route’s school-day trips</a></p>}
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="route-details">
      <h2 id="route-details">Exact route plan</h2>
      {scope==='assigned'&&<p className="hint">Read-only access to this assigned route. This does not include learner transport assignments.</p>}
      <p><strong>Route code:</strong> {route.code}</p>
      <p><strong>Status:</strong> {route.state==='DRAFT'?'Private draft':route.state==='PUBLISHED'?'Published · stops frozen':'Archived permanently'}</p>
      <p><strong>School-local time:</strong> {timezone}</p>
      {mayEdit&&<DraftRouteEditor {...editor} item={{kind:'rename',label:route.label}}/>}
      <h3>Ordered stops</h3>
      {stops.length?<ol className={styles.items}>{stops.map((stop)=><li key={stop.id} className={styles.item}>
        <h4>{stop.position}. {stop.label}</h4>
        <p><strong>Pickup:</strong> {stop.pickup?<time dateTime={stop.pickup}>{stop.pickup}</time>:'Not scheduled'}</p>
        <p><strong>Drop-off:</strong> {stop.dropOff?<time dateTime={stop.dropOff}>{stop.dropOff}</time>:'Not scheduled'}</p>
        {mayEdit&&<DraftRouteEditor {...editor} item={{kind:'edit',stop}}/>}
      </li>)}</ol>:<p>No stops yet. Add at least one stop before publishing.</p>}
    </section>
    {mayEdit&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="add-stop">
      <h2 id="add-stop">Append a planned stop</h2>
      {stops.length<TRANSPORT_STOP_LIMIT?<DraftRouteEditor {...editor} item={{kind:'append'}}/>:<p>This route reached its 80-stop limit.</p>}
    </section>}
    {canManage&&target&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="review-route">
      <h2 id="review-route">{target==='PUBLISHED'?'Review and publish route':'Review and archive route'}</h2>
      <RoutePublicationForm key={target+':'+route.revision} {...editor} target={target} code={route.code} label={route.label} stopCount={stops.length}/>
    </section>}
  </HomeworkFrame>;
}
