import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {transportId} from '../../../../../../lib/transport-staff-contracts';
import {IncompleteTripPlanRead,readStaffTripPlan} from '../../../../../../lib/transport-trip-api';
import {staffTripPath,tripDirectionLabel,tripPlanCheckPath,tripPlanCheckQuery,tripStateLabel,type TripScope} from '../../../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {exactTripRouteAccess} from '../../access';

export const metadata:Metadata={title:'Check exact route trip plan',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function CheckTripPlan({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params;
  const schoolId=transportId.safeParse(raw.schoolId),routeId=transportId.safeParse(raw.routeId);
  const query=tripPlanCheckQuery.safeParse(await searchParams);
  if(!schoolId.success||!routeId.success||!query.success)notFound();
  const {day,direction,routeAfter}=query.data;
  const scope:TripScope={school:schoolId.data,route:routeId.data,routeAfter};
  const {school,token,route,timezone}=await exactTripRouteAccess(scope,true);
  const checked=await academicView(readStaffTripPlan(token,scope,day,direction)).then(trip=>({kind:'checked' as const,trip})).catch((error:unknown)=>{
    if(error instanceof IncompleteTripPlanRead||(error instanceof ApiError&&(error.status===429||error.status>=500))||
      (error instanceof DOMException&&error.name==='TimeoutError')) return {kind:'unavailable' as const};
    throw error;
  });
  const list=staffTripPath(school.id,route.id,undefined,{routeAfter,from:day,to:day});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check exact trip plan" caption="Staff transport planning">
    <p><a className="text-link" href={list}>Back to trips on this date</a></p>
    <section className="panel" aria-labelledby="plan-check-record">
      <h2 id="plan-check-record">{route.label}: {tripDirectionLabel[direction]}</h2>
      <p>Route {route.code} · <time dateTime={day}>{day}</time> ({timezone}).</p>
      {checked.kind==='unavailable'?<>
        <p role="status">This exact plan could not be checked. Its status is unknown.</p>
        <p><a className="button secondary" href={tripPlanCheckPath(scope,day,direction)}>Check this plan again</a></p>
      </>:checked.trip?<>
        <p role="status">A {tripDirectionLabel[direction].toLowerCase()} trip is recorded: <strong>{tripStateLabel[checked.trip.state]}</strong>.</p>
        <p><a className="button secondary" href={staffTripPath(school.id,route.id,checked.trip.id,{routeAfter,from:day,to:day})}>Open this recorded trip</a></p>
      </>:<p role="status">No recorded trip was returned for this route, date and direction.</p>}
      <p className="hint">This read-only check does not establish who created a trip or whether an earlier planning request succeeded. No request was resent.</p>
    </section>
  </HomeworkFrame>;
}
