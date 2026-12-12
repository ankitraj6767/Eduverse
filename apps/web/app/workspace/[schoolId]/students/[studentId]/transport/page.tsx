import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {assignedStopCheckPath,canCheckAssignedPublishedStop,sealAssignedStopCheck} from '../../../../../../lib/transport-assigned-stop-check';
import {assignmentRouteOptions,assignmentStops,readCurrentTransportAssignment,transportStudentEligibility,UnverifiedCurrentTransportAssignment}
  from '../../../../../../lib/transport-assignment-api';
import {ASSIGNMENT_ROUTE_PAGE,staffAssignmentPath,staffAssignmentQuery} from '../../../../../../lib/transport-assignment-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactTransportStudent} from './access';
import {AssignTransportForm,RevokeTransportForm} from './forms';
import {StopTimes} from './times';

export const metadata:Metadata={title:'Student transport assignment',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function TransportStudent({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const ids=await params;
  const filter=staffAssignmentQuery.safeParse(await searchParams);
  if(!filter.success)notFound();
  const {school,student,token,base}=await exactTransportStudent(ids.schoolId,ids.studentId);
  const assignment=await academicView(readCurrentTransportAssignment(token,school.id,student.id).then(current=>({current})).catch((error:unknown)=>{
    if(error instanceof UnverifiedCurrentTransportAssignment||
      error instanceof ApiError&&[502,503,504].includes(error.status)||
      error instanceof DOMException&&error.name==='TimeoutError')return null;
    throw error;
  }));
  if(!assignment)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Student transport assignment" caption="Private staff transport">
    <nav className="workspace-tools" aria-label="Transport assignment navigation">
      <Link className="button secondary" prefetch={false} href={'/workspace/'+school.id+'/students/'+student.id}>Back to student record</Link>
    </nav>
    <section className={'panel '+styles.panel} aria-labelledby="assignment-current-unverified">
      <h2 id="assignment-current-unverified">Current assignment not verified</h2>
      <p role="status">The current assignment could not be checked. No assignment or change options are shown.</p>
      <p><a className="button secondary" href={staffAssignmentPath(school.id,student.id,filter.data)}>Retry this exact assignment</a></p>
    </section>
  </HomeworkFrame>;
  const {current}=assignment;
  const planLink=current&&canCheckAssignedPublishedStop(school.permissions)
    ?assignedStopCheckPath(school.id,student.id,await sealAssignedStopCheck(key(),token,{
      school:school.id,student:student.id,assignment:current.id,route:current.routeId,stop:current.stopId,origin:filter.data,
    })):null;
  const {eligible}=await academicView(transportStudentEligibility(token,school.id,student.id));
  const available=!current&&eligible;
  const options=available?await academicView(assignmentRouteOptions(token,school.id,filter.data.after)):[];
  const rows=options.slice(0,ASSIGNMENT_ROUTE_PAGE);
  const selected=filter.data.route?rows.find(({id})=>id===filter.data.route):undefined;
  if(available&&filter.data.route&&!selected)notFound();
  const stops=selected?await academicView(assignmentStops(token,school.id,selected.id)):[];
  const last=rows.at(-1);
  const more=options.length>ASSIGNMENT_ROUTE_PAGE&&last;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Student transport assignment" caption="Private staff transport">
    <nav className="workspace-tools" aria-label="Transport assignment navigation">
      <Link className="button secondary" prefetch={false} href={'/workspace/'+school.id+'/students/'+student.id}>Back to student record</Link>
      <a className="button secondary" href={base}>Refresh exact assignment</a>
    </nav>
    <p className="lead">Manage the published stop assignment for {student.displayName} only. These are planned school-local times, not live tracking.</p>
    <section className={'panel '+styles.panel} aria-labelledby="current-stop-assignment">
      <h2 id="current-stop-assignment">Current assignment</h2>
      {current?<>
        <p><strong>Route:</strong> {current.routeLabel}</p>
        <p><strong>Stop:</strong> {current.stopLabel}</p>
        <StopTimes pickup={current.pickup} dropOff={current.dropOff} timezone={current.timezone}/>
        <p>Assigned <time dateTime={current.assignedOn}>{current.assignedOn}</time> (school local).</p>
        {planLink&&<p><a className="button secondary" href={planLink} referrerPolicy="no-referrer">Check this assigned stop in the published route</a></p>}
        {!eligible&&<p>This student has no current placement for a new assignment. You may still revoke this exact record.</p>}
        <RevokeTransportForm key={current.id} school={school.id} student={student.id} studentName={student.displayName} assignment={current} url={base}/>
      </>:<p>No active transport assignment for this student.</p>}
      {!current&&!eligible&&<p>A current academic placement is required before assigning a stop. No routes have been opened.</p>}
    </section>
    {available&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="published-route-options">
      <h2 id="published-route-options">Choose a published route</h2>
      {rows.length?<ul className={styles.items}>{rows.map((row)=><li key={row.id} className={styles.item}>
        <p>{row.label} · {row.code}</p>
        <Link prefetch={false} aria-current={selected?.id===row.id?true:undefined} href={staffAssignmentPath(school.id,student.id,{after:filter.data.after,route:row.id})}
          aria-label={'Select route '+row.label}>Select route</Link>
      </li>)}</ul>:<p>No published routes on this page.</p>}
      {(filter.data.after||more)&&<nav aria-label="Published route pages" className="pagination">
        {filter.data.after&&<Link prefetch={false} href={base}>First page</Link>}
        {more&&<Link prefetch={false} href={staffAssignmentPath(school.id,student.id,{after:more.id})}>Next page</Link>}
      </nav>}
    </section>}
    {available&&selected&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="published-stop-options">
      <h2 id="published-stop-options">Stops for {selected.label}</h2>
      {stops.length?<AssignTransportForm key={selected.id} school={school.id} student={student.id} studentName={student.displayName}
        route={selected} stops={stops} after={filter.data.after} url={base}/>:<p>No published stops are available for this route.</p>}
    </section>}
  </HomeworkFrame>;
}
