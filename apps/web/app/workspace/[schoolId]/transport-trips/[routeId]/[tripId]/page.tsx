import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {staffRiderObservationHref,staffRiderObservationSession} from '../../../../../../lib/transport-rider-readback';
import {transportId} from '../../../../../../lib/transport-staff-contracts';
import {UnverifiedServiceDay} from '../../../../../../lib/transport-service-day-policy';
import {IncompleteStaffTripRoster,staffExactTrip,staffTripRiders} from '../../../../../../lib/transport-trip-api';
import {matchesRecordedServiceDayTrip,permittedTripActions,staffTripPath,tripDetailQuery,tripDirectionLabel,tripMarkLabel,tripStateLabel,TRIP_PAGE,
  validTripMarks,type TripScope} from '../../../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactTripRouteAccess} from '../../access';
import {RiderMarkForm,TripStateForm} from '../../forms';

export const metadata:Metadata={title:'Exact trip and frozen riders',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function TripDetail({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string;tripId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params;
  const schoolId=transportId.safeParse(raw.schoolId),routeId=transportId.safeParse(raw.routeId),tripId=transportId.safeParse(raw.tripId);
  const query=tripDetailQuery.safeParse(await searchParams);
  if(!schoolId.success||!routeId.success||!tripId.success||!query.success)notFound();
  const {routeAfter,tripAfter,riderAfter,from,to,recordedDirection}=query.data;
  const listContext={routeAfter,from,to};
  const scope:TripScope={school:schoolId.data,route:routeId.data,routeAfter};
  const {school,token,route,canPlan,schoolToday,timezone}=await exactTripRouteAccess(scope);
  const trip=await academicView(staffExactTrip(token,scope,tripId.data,recordedDirection!==undefined)).catch((cause:unknown)=>{
    if(cause instanceof UnverifiedServiceDay)notFound();
    throw cause;
  });
  if(!matchesRecordedServiceDayTrip(trip,query.data))notFound();
  const detailContext={...listContext,tripAfter,recordedDirection};
  const url=staffTripPath(school.id,route.id,trip.id,{...detailContext,riderAfter});
  const backUrl=staffTripPath(school.id,route.id,undefined,{...listContext,after:tripAfter});
  const all=trip.state==='READY'?[]:await academicView(staffTripRiders(token,scope,trip.id,riderAfter,{requireComplete:true})).catch((cause:unknown)=>{
    if(cause instanceof IncompleteStaffTripRoster||(cause instanceof ApiError&&cause.status>=500&&cause.status<=599)||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  });
  if(all===null)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Transport trip" caption="Exact staff transport trip">
    <a className="text-link" href={backUrl}>Back to trips for this route</a>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="frozen-roster-unavailable">
      <h2 id="frozen-roster-unavailable">Frozen rider roster unavailable</h2>
      <p>Riders and trip controls are hidden until this page can be checked.</p>
      <a className="text-link" href={url}>Retry this frozen rider page</a>
    </section>
  </HomeworkFrame>;
  const riders=all.slice(0,TRIP_PAGE),next=all.length>TRIP_PAGE&&riders.at(-1)?.studentId;
  const observer=riders.length?await staffRiderObservationSession():null;
  const checks=observer&&observer.token===token?await Promise.all(riders.map((rider)=>staffRiderObservationHref(key(),observer.binding,{
    school:school.id,route:route.id,trip:trip.id,day:trip.serviceOn,direction:trip.direction,tripRevision:trip.revision,
    rider:rider.studentId,mark:rider.mark,revision:rider.revision,context:{...detailContext,riderAfter},
  }))):[];
  const actions=permittedTripActions(trip,route,canPlan,schoolToday);
  const marks=validTripMarks(trip);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={tripDirectionLabel[trip.direction]+' trip'} caption="Exact staff transport trip">
    <a className="text-link" href={backUrl}>Back to trips for this route</a>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="exact-transport-trip">
      <h2 id="exact-transport-trip">Trip record</h2>
      <p><strong>Route:</strong> {route.label} ({route.code})</p>
      <p><strong>Service date:</strong> <time dateTime={trip.serviceOn}>{trip.serviceOn}</time> ({timezone})</p>
      <p><strong>Status:</strong> {tripStateLabel[trip.state]}</p>
      {trip.state==='READY'&&trip.serviceOn!==schoolToday&&<p>This trip can only start on its school-local service date.</p>}
      {actions.length>0&&<TripStateForm key={trip.revision} scope={scope} route={route} trip={trip} available={actions} url={url}/>}
    </section>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="exact-frozen-trip-riders">
      <h2 id="exact-frozen-trip-riders">Exact frozen rider roster</h2>
      {trip.state==='READY'?<p>No riders are shown before the trip starts.</p>:
        riders.length?<ul className={styles.items}>{riders.map((rider,index)=>{
          const check=checks[index];
          return <li key={rider.studentId} className={styles.item}>
          <h3>{rider.studentName}</h3>
          <p>{rider.stopLabel} · {tripMarkLabel[rider.mark]}</p>
          {check&&<p><a href={check} rel="noreferrer"
            aria-label={'Check recorded mark for '+rider.studentName}>Check recorded mark</a></p>}
          {!!marks.length&&<RiderMarkForm key={rider.revision} scope={scope} trip={trip} rider={rider} available={marks} after={riderAfter} url={url}/>}
        </li>;})}</ul>:<p>No frozen riders on this page.</p>}
      {trip.state!=='READY'&&(riderAfter||next)&&<nav className="pagination" aria-label="Frozen rider pages">
        {riderAfter&&<a href={staffTripPath(school.id,route.id,trip.id,detailContext)}>First page</a>}
        {next&&<a href={staffTripPath(school.id,route.id,trip.id,{...detailContext,riderAfter:next})}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
