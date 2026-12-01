import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {staffTransportRoutes} from '../../../../lib/transport-staff-api';
import {TRANSPORT_PAGE,transportQuery,transportStaffReadPath} from '../../../../lib/transport-staff-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {transportStaffAccess} from './access';
import {NewRouteForm} from './forms';

export const metadata:Metadata={title:'Staff transport routes',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
const states={DRAFT:'Private draft',PUBLISHED:'Published',ARCHIVED:'Archived permanently'};
export default async function TransportRouteList({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=transportQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token,canManage,scope,timezone,base}=await transportStaffAccess((await params).schoolId,false,query.data.assignedOnly==='true');
  const all=await academicView(staffTransportRoutes(token,school.id,scope,query.data.after));
  const shown=all.slice(0,TRANSPORT_PAGE);
  const visible=canManage?shown:shown.filter(({state})=>state==='PUBLISHED');
  const next=all.length>TRANSPORT_PAGE&&shown.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Staff transport routes" caption="Transport planning">
    <p className="lead">Read and prepare this school’s route plans and ordered stops. Times use the school’s local clock ({timezone}). This is not live tracking and does not assign learners.</p>
    <div className={styles.layout+(canManage?' '+styles.columns:'')}>
      <section className={'panel '+styles.panel} aria-labelledby="route-records">
        <h2 id="route-records">Route records</h2>
        {!canManage&&<p className="hint">{scope==='assigned'?'Your account can view only published routes assigned to you.':'Your account can view published routes only.'}</p>}
        {visible.length?<ul className={styles.items}>{visible.map((route)=><li className={styles.item} key={route.id}>
          <h3><a href={transportStaffReadPath(school.id,scope,route.id,scope==='assigned'?query.data.after:undefined)}>{route.label}</a></h3>
          <p>{route.code} · {states[route.state]}</p>
        </li>)}</ul>:<p>No transport routes are visible on this page.</p>}
        {(query.data.after||next)&&<nav className="pagination" aria-label="Route inventory pages">
          {query.data.after&&<a href={base}>First page</a>}
          {next&&<a href={transportStaffReadPath(school.id,scope,undefined,next)}>Next page</a>}
        </nav>}
      </section>
      {canManage&&<section className={'panel '+styles.panel} aria-labelledby="create-transport-route">
        <h2 id="create-transport-route">Create a private draft</h2>
        <p className="hint">Use a unique code. The code stays fixed and the route will not be visible as published until explicitly reviewed.</p>
        <NewRouteForm school={school.id}/>
      </section>}
    </div>
  </HomeworkFrame>;
}
