import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {key} from '../../../../../../../lib/auth';
import {
  UnverifiedAssignedStopPlan,assignedStopCheckPath,assignedStopCheckQuery,canCheckAssignedPublishedStop,openAssignedStopCheck,
  readExactAssignedStopPlan,readOrdinaryAssignedStopAccess,sameAssignedStopSnapshot,stillExactAssignedStop,
} from '../../../../../../../lib/transport-assigned-stop-check';
import {UnverifiedCurrentTransportAssignment,readCurrentTransportAssignment} from '../../../../../../../lib/transport-assignment-api';
import {staffAssignmentPath} from '../../../../../../../lib/transport-assignment-contracts';
import {transportId} from '../../../../../../../lib/transport-staff-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import {StopTimes} from '../times';

export const metadata:Metadata={title:'Check assigned stop in published route',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function AssignedStopCheck({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params,student=transportId.safeParse(raw.studentId);
  const query=assignedStopCheckQuery.safeParse(await searchParams);
  if(!student.success||student.data!==raw.studentId||!query.success)notFound();
  const {school,token}=await signedSchool(raw.schoolId);
  if(!canCheckAssignedPublishedStop(school.permissions))notFound();
  const scope=await openAssignedStopCheck(key(),token,school.id,student.data,query.data.selection);
  if(!scope)notFound();
  const back=staffAssignmentPath(school.id,student.data,scope.origin);
  const retry=assignedStopCheckPath(school.id,student.data,query.data.selection);
  const plan=await academicView((async()=>{
    const initial=await readCurrentTransportAssignment(token,school.id,student.data);
    if(!stillExactAssignedStop(initial,scope))notFound();
    const caps=await readOrdinaryAssignedStopAccess(token,school.id,school.permissions);
    if(!caps)notFound();
    if(caps.timezone!==initial.timezone)throw new UnverifiedAssignedStopPlan();
    const stop=await readExactAssignedStopPlan(token,scope,initial);
    const fresh=await signedSchool(school.id);
    if(fresh.token!==token||!canCheckAssignedPublishedStop(fresh.school.permissions))notFound();
    const current=await readCurrentTransportAssignment(token,school.id,student.data);
    if(!stillExactAssignedStop(current,scope))notFound();
    const latest=await readOrdinaryAssignedStopAccess(token,school.id,fresh.school.permissions);
    if(!latest)notFound();
    if(latest.timezone!==caps.timezone||!sameAssignedStopSnapshot(initial,current))throw new UnverifiedAssignedStopPlan();
    return {...stop,timezone:latest.timezone};
  })()).catch((error:unknown)=>{
    if(error instanceof UnverifiedAssignedStopPlan||error instanceof UnverifiedCurrentTransportAssignment||
      (error instanceof ApiError&&[502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  });
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private staff transport" title="Check assigned stop in published route">
    <RevalidatePrivatePage/>
    <p><a className="button secondary" href={back} referrerPolicy="no-referrer">Back to this transport assignment</a></p>
    {plan?<section className="panel" aria-labelledby="published-stop-plan">
      <h2 id="published-stop-plan">Verified published stop plan</h2>
      <p><strong>Published route:</strong> {plan.route}</p>
      <p><strong>Position {plan.position}:</strong> {plan.stop}</p>
      <StopTimes pickup={plan.pickup} dropOff={plan.dropOff} timezone={plan.timezone}/>
      <p>This is the saved published route plan for the exact recorded assignment. It does not confirm a trip, boarding, or real-time location.</p>
      <p><a href={retry} referrerPolicy="no-referrer">Check this exact assigned stop again</a></p>
    </section>:<section className="panel" aria-labelledby="unverified-stop-plan">
      <h2 id="unverified-stop-plan">Published stop not verified</h2>
      <p role="status">No planned stop, position or times are shown until this exact stop can be verified.</p>
      <p><a href={retry} referrerPolicy="no-referrer">Check this exact assigned stop again</a></p>
    </section>}
  </HomeworkFrame>;
}
