import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {adjacentStaffTripWindows} from '../../../../../lib/staff-transport-trip-window';
import {transportId} from '../../../../../lib/transport-staff-contracts';
import {ContradictoryStaffTripWindow,IncompleteArchivedTripWindow,staffTrips} from '../../../../../lib/transport-trip-api';
import {staffTripPath,tripCalendarShift,tripDirectionLabel,tripListQuery,tripStateLabel,TRIP_PAGE,type TripScope}
  from '../../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {exactTripRouteAccess} from '../access';
import {PlanTripForm} from '../forms';

export const metadata:Metadata={title:'Exact route trips',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function RouteTrips({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const ids=await params;
  const schoolId=transportId.safeParse(ids.schoolId),routeId=transportId.safeParse(ids.routeId);
  const raw=await searchParams;
  const routeAfter=transportId.optional().safeParse(raw.routeAfter);
  if(!schoolId.success||!routeId.success||!routeAfter.success||
    Object.keys(raw).some((key)=>!['routeAfter','from','to','after'].includes(key)))notFound();
  const query=tripListQuery.safeParse(raw);
  const scope:TripScope={school:schoolId.data,route:routeId.data,routeAfter:routeAfter.data};
  const {school,token,route,canPlan,schoolToday,timezone}=await exactTripRouteAccess(scope);
  const from=query.success?query.data.from??tripCalendarShift(schoolToday,-7):tripCalendarShift(schoolToday,-7);
  const to=query.success?query.data.to??tripCalendarShift(schoolToday,7):tripCalendarShift(schoolToday,7);
  const all=query.success?await academicView(staffTrips(token,scope,from,to,query.data.after,{requireCompleteArchive:route.state==='ARCHIVED'})).catch((cause:unknown)=>{
    if(cause instanceof ContradictoryStaffTripWindow||cause instanceof IncompleteArchivedTripWindow)return null;
    throw cause;
  }):[];
  const rows=all?.slice(0,TRIP_PAGE)??[],next=all!==null&&all.length>TRIP_PAGE&&rows.at(-1)?.id;
  const adjacent=query.success&&all!==null?adjacentStaffTripWindows(from,to):null;
  const dateWindowHref=(window:{from:string;to:string})=>
    staffTripPath(school.id,route.id,undefined,{routeAfter:scope.routeAfter,...window});
  const routeUrl=staffTripPath(school.id,route.id,undefined,{routeAfter:scope.routeAfter,from,to});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={route.label} caption="Exact transport route trips">
    <a href={staffTripPath(school.id,undefined,undefined,{routeAfter:scope.routeAfter})} className="text-link">Back to operable routes</a>
    <p>Route {route.code}. School time zone: {timezone}.</p>
    {route.state==='ARCHIVED'&&<p>Archived route history. No new trips can be planned.</p>}
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="trip-date-window">
      <h2 id="trip-date-window">School-local date window</h2>
      <form action={staffTripPath(school.id,route.id)} method="get" className={styles.form} aria-label="Filter exact route trips">
        {scope.routeAfter&&<input type="hidden" name="routeAfter" value={scope.routeAfter}/>}
        <label>From date<input name="from" type="date" required defaultValue={from}/></label>
        <label>To date<input name="to" type="date" required defaultValue={to}/></label>
        <div><button className="button secondary" type="submit">Apply date window</button></div>
      </form>
      {(adjacent?.previous||adjacent?.next)&&<nav className="pagination" aria-label="Adjacent route trip date windows">
        {adjacent?.previous&&<a href={dateWindowHref(adjacent.previous)}>Previous date window</a>}
        {adjacent?.next&&<a href={dateWindowHref(adjacent.next)}>Next date window</a>}
      </nav>}
      {!query.success&&<p role="alert">Choose an ordered school-local date window of at most 31 days.</p>}
    </section>
    {query.success&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="trip-records">
      <h2 id="trip-records">Trips on this route</h2>
      {all===null?<><p role="status">Trip records for this page could not be verified. No trip states are shown.</p>
        <p><a className="button secondary" href={staffTripPath(school.id,route.id,undefined,{
          routeAfter:scope.routeAfter,from,to,after:query.data.after,
        })}>Check this exact trip page again</a></p></>:rows.length?<ul className={styles.items}>{rows.map((trip)=><li key={trip.id} className={styles.item}>
        <a href={staffTripPath(school.id,route.id,trip.id,{routeAfter:scope.routeAfter,from,to,tripAfter:query.data.after})}>
          {trip.serviceOn} · {tripDirectionLabel[trip.direction]}</a>
        <p>{tripStateLabel[trip.state]}</p>
      </li>)}</ul>:<p>No trips in this window.</p>}
      {all!==null&&(query.data.after||next)&&<nav className="pagination" aria-label="Exact route trip pages">
        {query.data.after&&<a href={routeUrl}>First page</a>}
        {next&&<a href={staffTripPath(school.id,route.id,undefined,{routeAfter:scope.routeAfter,from,to,after:next})}>Next page</a>}
      </nav>}
    </section>}
    {query.success&&all!==null&&canPlan&&route.state==='PUBLISHED'&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="plan-trip">
      <h2 id="plan-trip">Plan a route trip</h2>
      <PlanTripForm scope={scope} route={route} today={schoolToday} url={routeUrl}/>
    </section>}
  </HomeworkFrame>;
}
