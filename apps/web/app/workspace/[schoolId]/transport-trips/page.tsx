import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {staffOperableTripRoutes} from '../../../../lib/transport-trip-api';
import {staffTripPath,tripRouteListQuery,TRIP_PAGE} from '../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffTripAccess} from './access';

export const metadata:Metadata={title:'Transport trips',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function TripsHome({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const view=tripRouteListQuery.safeParse(await searchParams);
  if(!view.success)notFound();
  const {school,token,canPlan,schoolToday,timezone}=await staffTripAccess((await params).schoolId);
  const all=await academicView(staffOperableTripRoutes(token,school.id,view.data.routeAfter));
  const rows=all.slice(0,TRIP_PAGE),next=all.length>TRIP_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Transport trips" caption="Staff route operations">
    <p className="lead">Open an authorized route to operate school-local trips. No live tracking, GPS, messages, or broad learner directory.</p>
    <p>Today at school: <time dateTime={schoolToday}>{schoolToday}</time> ({timezone}).</p>
    <section className={'panel '+styles.panel} aria-labelledby="operable-routes">
      <h2 id="operable-routes">{canPlan?'Authorized trip routes':'Assigned trip routes'}</h2>
      {rows.length?<ul className={styles.items}>{rows.map((route)=><li key={route.id} className={styles.item}>
        <h3><a href={staffTripPath(school.id,route.id,undefined,{routeAfter:view.data.routeAfter})}>{route.label}</a></h3>
        <p>{route.code} · {route.state==='PUBLISHED'?'Published':'Archived route history'}</p>
      </li>)}</ul>:<p>No operable routes on this page.</p>}
      {(view.data.routeAfter||next)&&<nav className="pagination" aria-label="Operable route pages">
        {view.data.routeAfter&&<a href={staffTripPath(school.id)}>First page</a>}
        {next&&<a href={staffTripPath(school.id,undefined,undefined,{routeAfter:next})}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
