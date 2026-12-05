import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {assignedRecordedEndPath,assignedRecordedEndQuery,readAssignedRecordedEnd} from '../../../../../../../lib/transport-assigned-recorded-end';
import {staffTransportDetail} from '../../../../../../../lib/transport-staff-api';
import {transportId} from '../../../../../../../lib/transport-staff-contracts';
import {mayOpenRouteServiceDay,routeServiceDayPath} from '../../../../../../../lib/transport-service-day-api';
import {samePublishedRoute,UnverifiedServiceDay} from '../../../../../../../lib/transport-service-day-policy';
import {tripDirectionLabel} from '../../../../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {transportStaffAccess} from '../../../access';

export const metadata:Metadata={title:'Check recorded trip end',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function AssignedRecordedEnd({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,routeId}=await params;
  const schoolKey=transportId.safeParse(schoolId),routeKey=transportId.safeParse(routeId);
  const selected=assignedRecordedEndQuery.safeParse(await searchParams);
  if(!schoolKey.success||!routeKey.success||!selected.success)notFound();
  const input=selected.data;
  const access=async()=>{
    const result=await transportStaffAccess(schoolKey.data,false,true);
    if(result.school.id!==schoolKey.data||result.scope!=='assigned'||!mayOpenRouteServiceDay(result.school.permissions,'assigned'))notFound();
    return result;
  };
  const {school,token,timezone}=await access();
  const back=routeServiceDayPath(school.id,routeKey.data,'assigned');
  let confirmed=false;
  let routeLabel='';
  try{
    const first=await academicView(staffTransportDetail(token,school.id,routeKey.data,'assigned'));
    if(first.route.id!==routeKey.data||first.route.state!=='PUBLISHED')notFound();
    if(await academicView(readAssignedRecordedEnd(token,school.id,routeKey.data,timezone,input))){
      const current=await access();
      const second=await academicView(staffTransportDetail(current.token,school.id,routeKey.data,'assigned'));
      if(current.token===token&&current.timezone===timezone&&samePublishedRoute(first.route,second.route)){
        confirmed=true;
        routeLabel=first.route.label;
      }
    }
  }catch(cause){
    if(!(cause instanceof UnverifiedServiceDay||
      (cause instanceof ApiError&&(cause.status===429||cause.status>=500))||
      (cause instanceof DOMException&&['TimeoutError','AbortError'].includes(cause.name))||cause instanceof TypeError))throw cause;
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check recorded trip end" caption="Assigned transport">
    <p><a href={back}>Back to this route’s school-day trips</a></p>
    <section className="panel" aria-labelledby="recorded-trip-end">
      <h2 id="recorded-trip-end">Recorded end</h2>
      {confirmed?<><p><strong>Ended is recorded for this trip.</strong></p>
        <p>{routeLabel} · {tripDirectionLabel[input.direction]} · <time dateTime={input.day}>{input.day}</time> ({timezone})</p>
        <p>This checks the recorded trip state only. It does not show who ended the trip, vehicle location, or rider attendance.</p></>:
        <><p role="status">The selected recorded end could not be verified. No trip state is shown.</p>
          <p><a href={assignedRecordedEndPath(school.id,routeKey.data,input)}>Check this selection again</a></p></>}
    </section>
  </HomeworkFrame>;
}
