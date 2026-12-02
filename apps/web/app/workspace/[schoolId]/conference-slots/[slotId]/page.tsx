import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {schoolIdSchema} from '../../../../../lib/contracts';
import {IncompleteConferenceSlotRead,readExactStaffConferenceSlot} from '../../../../../lib/staff-conference-api';
import {conferencePath,conferenceSlotCheckPath,conferenceSlotCheckQuery,type StaffConferenceSlot} from '../../../../../lib/staff-conference-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {exactConferenceClass,staffConferenceAccess} from '../access';
import {ConferenceTimes} from '../times';

export const metadata:Metadata={title:'Check exact conference slot',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function currentState(row:StaffConferenceSlot,now:number){
  if(row.state==='CANCELLED')return 'Cancelled';
  if(Date.parse(row.endsAt)<=now)return row.reserved?'Ended with a reservation recorded':'Ended with no reservation recorded';
  if(Date.parse(row.startsAt)<=now)return row.reserved?'Started with a reservation recorded':'Started with no reservation recorded';
  return row.reserved?'Upcoming and reserved':'Upcoming and unreserved';
}

export default async function ExactConferenceSlotPage({params,searchParams}:{
  params:Promise<{schoolId:string;slotId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params,slot=schoolIdSchema.safeParse(raw.slotId),query=conferenceSlotCheckQuery.safeParse(await searchParams);
  if(!slot.success||!query.success)notFound();
  const {year,class:cls,after}=query.data;
  const access=await staffConferenceAccess(raw.schoolId);
  const scope={school:access.school.id,year,cls};
  const own=await exactConferenceClass(access,scope);
  const result=await academicView(readExactStaffConferenceSlot(access.token,scope,slot.data))
    .then(row=>({kind:'checked' as const,row})).catch((error:unknown)=>{
      if(error instanceof IncompleteConferenceSlotRead||(error instanceof ApiError&&(error.status===429||error.status>=500))||
        (error instanceof DOMException&&error.name==='TimeoutError'))return {kind:'unavailable' as const};
      throw error;
    });
  if(result.kind==='checked'&&!result.row)notFound();
  return <HomeworkFrame schoolId={access.school.id} schoolName={access.school.displayName}
    title="Check exact conference slot" caption={own.label+' · Section '+own.section+' · '+own.yearLabel}>
    <p><a className="text-link" href={conferencePath(scope.school,{year,class:cls,after})}>Back to this class’s slots</a></p>
    <section className="panel" aria-labelledby="exact-conference-current-state">
      <h2 id="exact-conference-current-state">Current recorded status</h2>
      {result.kind==='unavailable'?<>
        <p role="status">This exact slot could not be checked. Its status is unknown.</p>
        <p><a className="button secondary" href={conferenceSlotCheckPath(scope,slot.data,after)}>Check this slot again</a></p>
      </>:result.row&&<>
        <h3>{result.row.label}</h3>
        <p>Facilitator: {result.row.facilitatorLabel}</p>
        <ConferenceTimes start={result.row.startsAt} end={result.row.endsAt} timezone={result.row.timezone}/>
        <p role="status"><strong>{currentState(result.row,Date.now())}</strong> · Recorded revision {result.row.revision}</p>
      </>}
      <p className="hint">This read-only check does not show who changed a reservation, whether anyone attended, or whether an earlier request succeeded. No change was resent.</p>
    </section>
  </HomeworkFrame>;
}
