import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {staffTransportDetail} from '../../../../../../lib/transport-staff-api';
import {transportDetailQuery,transportId,transportStaffReadPath} from '../../../../../../lib/transport-staff-contracts';
import {assignedTripStatusHref} from '../../../../../../lib/transport-assigned-trip-status';
import {assignedRecordedEndHref} from '../../../../../../lib/transport-assigned-recorded-end';
import {staffTripCapability} from '../../../../../../lib/transport-trip-api';
import {recordedServiceDayTripPath,tripStateLabel,type TripRecord} from '../../../../../../lib/transport-trip-contracts';
import {mayOpenRouteServiceDay,readRouteServiceDay,routeServiceDayPath} from '../../../../../../lib/transport-service-day-api';
import {samePublishedRoute,UnverifiedServiceDay} from '../../../../../../lib/transport-service-day-policy';
import {HomeworkFrame} from '../../../homework/frame';
import {transportStaffAccess} from '../../access';

export const metadata:Metadata={title:'Exact route school-day trips',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function RouteServiceDay({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,routeId}=await params;
  const id=transportId.safeParse(routeId);
  const filters=await searchParams;
  const query=transportDetailQuery.safeParse(filters);
  if(!id.success||!query.success||Object.keys(filters).some(key=>key!=='assignedOnly'))notFound();
  const {school,token,scope,timezone}=await transportStaffAccess(schoolId,false,query.data.assignedOnly==='true');
  if(!mayOpenRouteServiceDay(school.permissions,scope))notFound();
  const {route}=await academicView(staffTransportDetail(token,school.id,id.data,scope));
  if(route.state!=='PUBLISHED')notFound();
  const caps=await academicView(staffTripCapability(token,school.id));
  if(!caps.canRead||(scope==='assigned'&&caps.canPlan))notFound();
  let records:Awaited<ReturnType<typeof readRouteServiceDay>>|null=null;
  if(caps.timezone===timezone){
    try{
      const reading=await academicView(readRouteServiceDay(token,{school:school.id,route:route.id},caps.schoolToday));
      // A broad trip read can serve archives; never show that reply through a stale published route.
      const checked=await academicView(staffTransportDetail(token,school.id,route.id,scope));
      if(checked.route.state!=='PUBLISHED')notFound();
      if(samePublishedRoute(route,checked.route))records=reading;
    }
    catch(cause){
      if(!(cause instanceof UnverifiedServiceDay||
        (cause instanceof ApiError&&(cause.status===429||cause.status>=500))||
        (cause instanceof DOMException&&['TimeoutError','AbortError'].includes(cause.name))||cause instanceof TypeError))throw cause;
    }
  }
  const row=(label:string,trip:TripRecord|null)=>{
    const link=trip?recordedServiceDayTripPath(school.id,route.id,scope,caps.schoolToday,trip):null;
    const status=trip?assignedTripStatusHref(school.id,route.id,scope,school.permissions,caps.schoolToday,trip):null;
    const end=trip?assignedRecordedEndHref(school.id,route.id,scope,caps.schoolToday,trip):null;
    return <div><dt>{label} trip</dt><dd>{trip?tripStateLabel[trip.state]:'No '+label.toLowerCase()+' trip shown for your access'}
      {link&&<p><a href={link} className="text-link">Open this recorded {label.toLowerCase()} trip</a></p>}
      {status&&<p><a href={status} className="text-link" aria-label={'Check recorded '+label.toLowerCase()+' trip status'}>Check recorded trip status</a></p>}
      {end&&<p><a href={end} className="text-link" aria-label={'Check recorded end for '+label.toLowerCase()+' trip'}>Check recorded end</a></p>}</dd></div>;
  };
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="School-day trips for this route" caption="Staff transport">
    <p><a href={transportStaffReadPath(school.id,scope,route.id)}>Back to exact route plan</a></p>
    <section className="panel" aria-labelledby="route-service-summary">
      <h2 id="route-service-summary">{route.label}</h2>
      {records?<><p>Route {route.code} · School-local service day <time dateTime={caps.schoolToday}>{caps.schoolToday}</time> ({caps.timezone})</p>
        <dl className="summary-grid">
          {row('Pickup',records.pickup)}
          {row('Drop-off',records.dropOff)}
        </dl>
        <p>These are recorded service-day states, not live vehicle location, arrival, or rider attendance.</p>
      </>:<p role="status">The current service day or trip records could not be verified. No trip states are shown.</p>}
      <p><a className="button secondary" href={routeServiceDayPath(school.id,route.id,scope)}>Check this route again</a></p>
    </section>
  </HomeworkFrame>;
}
