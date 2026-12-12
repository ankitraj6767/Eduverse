import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {readCurrentSubstitutionDetail,UnverifiedSubstitutionDetail} from '../../../../../../lib/staff-substitution-api';
import {canUseSubstitutionTarget,staffSubstitutionPath,substitutionLabel,substitutionOccurrence,substitutionOptionalCursor} from '../../../../../../lib/staff-substitution-contracts';
import {substitutionId} from '../../../../../../lib/teacher-substitution-capability-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {staffSubstitutionAccess} from '../../access';
import {ChangeTeacherCover} from '../../forms';

export const metadata:Metadata={title:'Exact teacher substitution',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
function unavailable(cause:unknown){
  return cause instanceof UnverifiedSubstitutionDetail ||
    (cause instanceof ApiError && [429,502,503,504].includes(cause.status)) ||
    (cause instanceof DOMException && cause.name==='TimeoutError') ||
    (cause instanceof TypeError && cause.message==='fetch failed');
}
export default async function ExactTeacherSubstitution({params,searchParams}:{
  params:Promise<{schoolId:string;substitutionId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const raw=await params,query=await searchParams;
  const recordId=substitutionId.safeParse(raw.substitutionId),selected=substitutionOccurrence.safeParse(query);
  if(!recordId.success||!selected.success)notFound();
  const {school,token,grants}=await staffSubstitutionAccess(raw.schoolId,'canRead');
  const scope={school:school.id,...selected.data};
  const result=await academicView(readCurrentSubstitutionDetail(token,scope,recordId.data,grants.canDraft||grants.canPublish))
    .catch((cause:unknown)=>{if(unavailable(cause))return null;throw cause;});
  // Cursors only suggest which occurrence pages to reopen. The exact reads never use them.
  const coverCursor=substitutionOptionalCursor.safeParse(query.coverAfter);
  const candidateCursor=substitutionOptionalCursor.safeParse(query.candidateAfter);
  const coverAfter=coverCursor.success&&coverCursor.data&&coverCursor.data<recordId.data?coverCursor.data:undefined;
  const candidateAfter=grants.canDraft&&result?.context.canDraftHere&&candidateCursor.success?candidateCursor.data:undefined;
  const cursors={coverAfter,candidateAfter};
  const back=staffSubstitutionPath(school.id,scope,undefined,cursors);
  const check=staffSubstitutionPath(school.id,scope,recordId.data,cursors);
  if(!result)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Manual timetable" title="Exact teacher substitution">
    <p><a href={back}>Back to this dated occurrence</a></p>
    <section className="panel" aria-labelledby="unverified-cover-heading">
      <h2 id="unverified-cover-heading">Current substitution not verified</h2>
      <p role="alert">We could not verify the current substitution. Checking again does not assign or cancel cover.</p>
      <p><a href={check}>Check this exact substitution again</a></p>
    </section>
  </HomeworkFrame>;
  const {context,record,flags}=result;
  const assign=flags&&canUseSubstitutionTarget(grants,record,'ASSIGNED',flags);
  const cancel=flags&&canUseSubstitutionTarget(grants,record,'CANCELLED',flags);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Manual timetable" title="Exact teacher substitution">
    <p><a href={back}>Back to this dated occurrence</a></p>
    <section className="panel" aria-labelledby="exact-cover-heading">
      <h2 id="exact-cover-heading">{record.candidateLabel}</h2>
      <p>{context.classLabel} · {context.subjectLabel}</p>
      <p>Current timetable: {context.coverOn} · {context.startsAt} to {context.endsAt} ({context.timezone})</p>
      <p>{substitutionLabel[record.state]} · Revision {record.revision} · Substitution {record.id}</p>
      {record.timezone!==context.timezone&&<p>Recorded proposal timezone: {record.timezone}. The hours above show the current timetable, not the original proposal.</p>}
      {!assign&&!cancel&&<p>No change is available for this exact record. Its status, separate reviewer requirement, teacher availability or school schedule may prevent action.</p>}
      {assign&&<ChangeTeacherCover scope={scope} context={context} record={record} target="ASSIGNED" checkHref={check}/>}
      {cancel&&<ChangeTeacherCover scope={scope} context={context} record={record} target="CANCELLED" checkHref={check}/>}
    </section>
  </HomeworkFrame>;
}
