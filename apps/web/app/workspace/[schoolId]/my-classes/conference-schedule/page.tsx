import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../lib/auth';
import {ownConferenceQuery,ownConferenceScope,ownConferencePath} from '../../../../../lib/own-assigned-conference-contracts';
import {openOwnConferenceSchool,readOwnConferenceSchedule} from '../../../../../lib/own-assigned-conference-api';
import {HomeworkFrame} from '../../homework/frame';
import {OwnConferenceRetainedGuard} from './retained-guard';

export const metadata:Metadata={title:'My recorded conference slots',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const utc=(value:string)=>value.slice(0,16).replace('T',' ')+' UTC';

export default async function OwnAssignedConferencePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=ownConferenceQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const q=query.data,parsed=ownConferenceScope.safeParse({schoolId:(await params).schoolId,yearId:q.year,classId:q.class});
  if(!parsed.success)notFound();
  const scope=parsed.data,token=await sessionToken();
  if(!token)redirect('/workspace');
  const school=await openOwnConferenceSchool(token,scope.schoolId).catch(()=>null);
  if(!school)notFound();
  const view=await readOwnConferenceSchedule(token,school,scope,q.after).catch(()=>null);
  if(!view)notFound();
  return <HomeworkFrame schoolId={view.school.id} schoolName={view.school.displayName} caption="Private assigned staff view"
    title="My recorded conference slots" beforeMain={<OwnConferenceRetainedGuard/>}>
    <p><a className="text-link" href={'/workspace/'+view.school.id+'/my-classes'}>Back to my assigned classes</a></p>
    <section className="panel" aria-labelledby="own-conference-heading">
      <h2 id="own-conference-heading">{view.group.label} · {view.group.section} · {view.group.yearLabel}</h2>
      <p>Only your recorded slots in this assigned class. Times are shown in UTC with the originally recorded school timezone.
        Recorded open or reserved states do not establish current availability, delivery, or physical attendance.</p>
      <p>This view does not plan, cancel or change appointments. Each returned page is shown in time order.</p>
      {view.slots.length?<ul className="academic-list" aria-label="Recorded slots">{view.slots.map((slot,index)=><li key={index}>
        <span><time dateTime={slot.startsAt}>{utc(slot.startsAt)}</time> to <time dateTime={slot.endsAt}>{utc(slot.endsAt)}</time></span>
        <span>Recorded timezone: {slot.timezone}</span><strong>{slot.state}</strong>
      </li>)}</ul>:<p role="status">No own conference slots were returned on this checked page.</p>}
      {(q.after||view.next)&&<nav className="pagination" aria-label="My conference slot pages">
        {q.after&&<a href={ownConferencePath(scope)}>First page</a>}
        {view.next&&<a href={ownConferencePath(scope,view.next)}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
