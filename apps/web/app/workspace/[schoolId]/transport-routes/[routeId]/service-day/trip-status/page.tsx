import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../../lib/auth';
import {assignedTripStatusPath,assignedTripStatusQuery,readAssignedTripStatus} from '../../../../../../../lib/transport-assigned-trip-status';
import {transportId} from '../../../../../../../lib/transport-staff-contracts';
import {routeServiceDayPath} from '../../../../../../../lib/transport-service-day-api';
import {tripDirectionLabel,tripStateLabel} from '../../../../../../../lib/transport-trip-contracts';
import {HomeworkFrame} from '../../../../homework/frame';

export const metadata:Metadata={title:'Check assigned trip record',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function AssignedTripStatus({params,searchParams}:{
  params:Promise<{schoolId:string;routeId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,routeId}=await params;
  const school=transportId.safeParse(schoolId),route=transportId.safeParse(routeId);
  const selected=assignedTripStatusQuery.safeParse(await searchParams);
  if(!school.success||!route.success||!selected.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const checked=await readAssignedTripStatus(token,school.data,route.data,selected.data);
  const current=checked&&await sessionToken()===token?checked:null;
  return <HomeworkFrame schoolId={school.data} schoolName={current?.schoolName??'School'} title="Check assigned trip record" caption="Assigned transport">
    <p><a href={routeServiceDayPath(school.data,route.data,'assigned')}>Back to this route’s school-day trips</a></p>
    <section className="panel" aria-labelledby="assigned-trip-record">
      <h2 id="assigned-trip-record">Exact recorded trip status</h2>
      {current?<><dl className="summary-grid">
        <div><dt>Recorded state</dt><dd>{tripStateLabel[current.record.state]}</dd></div>
        <div><dt>Direction</dt><dd>{tripDirectionLabel[current.record.direction]}</dd></div>
        <div><dt>School-local service day</dt><dd><time dateTime={current.record.serviceOn}>{current.record.serviceOn}</time> ({current.timezone})</dd></div>
        <div><dt>Recorded revision</dt><dd>{current.record.revision}</dd></div>
      </dl><p>This records the selected trip state only. It does not show who changed it, vehicle location, physical pickup or drop-off, or rider attendance. No trip was changed by this check.</p></>:
      <><p role="status">The selected trip record could not be verified. No trip state is shown.</p>
        <p><a href={assignedTripStatusPath(school.data,route.data,selected.data)}>Check this selection again</a></p></>}
    </section>
  </HomeworkFrame>;
}
